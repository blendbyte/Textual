#import "IRCWorld.h"
#import "IRCClient.h"
#import "IRCServer.h"
#import "IRCClientConfig.h"
#import "IRCChannel.h"
#import "IRCChannelConfig.h"
#import "TVCLogView.h"
#import "TVCLogController.h"
#import "TLOLocalization.h"
#import "TVCLogLinePrivate.h"
#import "TVCLogControllerHistoricLogFilePrivate.h"
#import "TXMenuController.h"
#import "TXMasterController.h"
#import "TVCMainWindow.h"
#import "TPCPathInfoPrivate.h"
#import "TLOFileLoggerPrivate.h"
#import "TPCPreferencesLocalPrivate.h"
#import "TPCPreferencesUserDefaults.h"

/* AppKit applies a separate focus check to every menu when another app is
   frontmost. Exercise the query menu's own validation in this test host. */
@interface TXMenuController (TranscriptTestMenuValidation)
- (BOOL)_validateMenuItem:(NSMenuItem *)item;
@end

typedef void (^ProbeStep)(void);
static NSMutableArray<ProbeStep> *steps;
static NSDate *deadline;
static NSArray *lastRows;

static void Fail(NSString *detail)
{
	fprintf(stderr, "FAIL %s\n", detail.UTF8String);
	exit(2);
}

static void Advance(void)
{
	if (steps.count == 0) {
		fputs("PASS END TO END\n", stderr);
		exit(0);
	}
	ProbeStep next = steps.firstObject;
	[steps removeObjectAtIndex:0];
	deadline = [NSDate dateWithTimeIntervalSinceNow:30];
	dispatch_async(dispatch_get_main_queue(), next);
}

static void Step(ProbeStep step)
{
	[steps addObject:^{ step(); Advance(); }];
}

static void Check(NSString *label, BOOL success, ProbeStep retry)
{
	if (success) {
		fprintf(stderr, "PASS %s\n", label.UTF8String);
		Advance();
	} else if (deadline.timeIntervalSinceNow < 0) {
		Fail([NSString stringWithFormat:@"%@, last rows %@", label, lastRows]);
	} else {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), retry);
	}
}

static void Poll(NSString *label, BOOL (^predicate)(void))
{
	Check(label, predicate(), ^{ Poll(label, predicate); });
}

static NSArray *Tokens(NSArray *rows)
{
	NSMutableArray *tokens = [NSMutableArray array];
	for (NSDictionary *row in rows) {
		NSString *text = row[@"text"];
		NSRange start = [text rangeOfString:@"txprobe-"];
		if (start.location != NSNotFound) [tokens addObject:[text substringFromIndex:start.location].trim];
	}
	return tokens;
}

static void CheckView(NSString *label, IRCTreeItem *item, NSArray *expected)
{
	ProbeStep retry = ^{ CheckView(label, item, expected); };
	if (!item.viewController.viewIsLoaded) {
		Check(label, NO, retry);
		return;
	}
	NSString *script = @"Textual.finishedLoadingHistory && Array.from(document.querySelectorAll('#messageBuffer div.line'), row => ({id:row.id, nick:row.querySelector('.sender')?.getAttribute('data-nickname') || '', historic:row.classList.contains('historic'), divider:row.nextElementSibling?.classList.contains('session_indicator') || false, text:row.textContent.trim()}))";
	[item.viewController.backingView evaluateJavaScript:script completionHandler:^(id value) {
		lastRows = [value isKindOfClass:NSArray.class] ? value : @[];
		for (NSDictionary *row in lastRows) {
			if (([row[@"text"] containsString:@"Begin Session"] || [row[@"text"] containsString:@"End Session"]) &&
				![row[@"nick"] isEqualToString:@"ReplayPeer"]) {
				Fail([NSString stringWithFormat:@"session marker in restored view: %@", row[@"text"]]);
			}
		}
		Check(label, [value isKindOfClass:NSArray.class] && [Tokens(lastRows) isEqual:expected], retry);
	}];
}

static void Activate(NSMenuItem *item)
{
	if (!item || ![NSApp sendAction:item.action to:item.target from:item]) Fail(@"menu action");
}

static void Write(NSString *data, NSString *path)
{
	NSError *error = nil;
	if (![data writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error]) Fail(error.description);
}

static void RunTranscriptProbe(TXMasterController *master)
{
	if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"local.textual.transcript-test"]) Fail(@"isolation");
	steps = [NSMutableArray array];
	NSURL *folder = [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/TranscriptFixture"] isDirectory:YES];
	[NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	NSData *bookmark = [folder bookmarkDataWithOptions:NSURLBookmarkCreationWithSecurityScope includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
	if (!bookmark) Fail(@"create transcript bookmark");
	[TPCPathInfo setTranscriptFolderURL:bookmark];
	[TPCPreferences setLogToDisk:YES];
	[RZUserDefaults() setBool:YES forKey:@"ReloadScrollbackOnLaunch"];
	[RZUserDefaults() setBool:YES forKey:@"ServerListRetainsQueriesBetweenRestarts"];
	IRCClientConfigMutable *cfg = [IRCClientConfigMutable new];
	cfg.connectionName = @"Transcript Fixture";
	cfg.nickname = @"Runner";
	IRCServerMutable *server = [IRCServerMutable new];
	server.serverAddress = @"127.0.0.1";
	server.serverPort = (uint16_t)atoi(getenv("TEXTUAL_TEST_PORT"));
	server.prefersSecuredConnection = NO;
	cfg.serverList = @[server];
	IRCClient *client = [master.world createClientWithConfig:[cfg copy]];

	NSArray *live = @[@"txprobe-old", @"txprobe-repeat", @"txprobe-repeat"];
	NSArray *merged = [@[@"txprobe-archive"] arrayByAddingObjectsFromArray:live];
	NSArray *reopened = [merged arrayByAddingObject:@"txprobe-reopen"];
	NSArray *all = [reopened arrayByAddingObject:@"txprobe-manual"];
	__block IRCChannel *query;
	__block NSString *path;
	NSMenu *menu = master.menuController.mainMenuQueryMenu;
	NSMenuItem *reload = [menu itemWithTag:MTMMQueryReloadLogs];
	NSMenuItem *close = [menu itemWithTag:MTMMQueryCloseQuery];

	Step(^{ [client connect]; });
	[steps addObject:^{ Poll(@"loopback registration", ^{ return client.isLoggedIn; }); }];
	Step(^{ [client sendLine:@"PRIVMSG TestControl :initial"]; });
	ProbeStep selectQuery = ^{
		Poll(@"incoming message opens query", ^BOOL{
			query = [client findChannel:@"ReplayPeer"];
			if (query) [master.mainWindow select:query];
			return query != nil;
		});
	};
	[steps addObject:selectQuery];
	[steps addObject:^{ CheckView(@"initial live messages", query, live); }];
	Step(^{
		path = [TLOFileLogger writePathForItem:query];
		NSString *archive = [NSString stringWithFormat:@"[2020-01-01T09:00:00+0000] %@\n"
			@"[2020-01-01T09:30:00+0000] <ReplayPeer> %@\n"
			@"[2020-01-01T10:00:00+0000] <ReplayPeer> txprobe-archive\n"
			@"[2020-01-01T10:01:00+0000] %@\n", TXTLS(@"IRC[qrg-ua]"), TXTLS(@"IRC[qrg-ua]"), TXTLS(@"IRC[d5d-uy]")];
		Write(archive, [path stringByAppendingPathComponent:@"2020-01-01.txt"]);
		NSMenuItem *chatReload = [master.menuController.channelViewGeneralMenu itemWithTag:MTWKGeneralReloadLogs];
		NSString *title = TXTLS(@"BasicLanguage[reload-query-logs]");
		if (![title isEqualToString:@"Reload logs"] || ![reload.title isEqualToString:title] || ![chatReload.title isEqualToString:title] || ![master.menuController _validateMenuItem:reload] || reload.hidden) {
			Fail([NSString stringWithFormat:@"query menu %@, main %d, sheet %@, selected %@, folder %@", reload,
				master.mainWindow.isMainWindow, master.mainWindow.attachedSheet.title, master.mainWindow.selectedChannel.name, [TPCPathInfo transcriptFolder]]);
		}
		Activate(reload);
	});
	[steps addObject:^{ CheckView(@"merging preserves both identical messages", query, merged); }];
	Step(^{
		BOOL foundQuotedMarker = NO;
		for (NSDictionary *row in lastRows) {
			if ([row[@"nick"] isEqualToString:@"ReplayPeer"] && [row[@"text"] containsString:TXTLS(@"IRC[qrg-ua]")]) foundQuotedMarker = YES;
		}
		if (!foundQuotedMarker) Fail(@"a user-authored copy of the marker was lost");
		Activate(reload);
	});
	[steps addObject:^{
		Poll(@"second reload completes", ^BOOL{ return ![[query.viewController valueForKey:@"reloadingHistory"] boolValue]; });
	}];
	[steps addObject:^{ CheckView(@"second reload preserves order and multiplicity", query, merged); }];

	ProbeStep closed = ^{ Poll(@"Close Query removed the view", ^BOOL{ return [client findChannel:@"ReplayPeer"] == nil; }); };
	Step(^{ Activate(close); });
	[steps addObject:closed];
	Step(^{ [client sendLine:@"PRIVMSG TestControl :reopen"]; });
	[steps addObject:selectQuery];
	[steps addObject:^{ CheckView(@"reopened query shows history followed by one live line", query, reopened); }];
	Step(^{
		NSMutableArray *dividers = [NSMutableArray array];
		for (NSDictionary *row in lastRows) {
			if ([row[@"text"] containsString:@"txprobe-"] &&
				[row[@"historic"] boolValue] == [row[@"text"] containsString:@"txprobe-reopen"]) Fail(@"history classification");
			if ([row[@"divider"] boolValue]) [dividers addObject:row];
		}
		if (![Tokens(dividers) isEqual:@[@"txprobe-repeat"]]) Fail(@"session divider before the live message");
		[RZUserDefaults() setBool:NO forKey:@"ServerListRetainsQueriesBetweenRestarts"];
		Activate(close);
	});
	[steps addObject:closed];
	Step(^{ [client sendLine:@"PRIVMSG TestControl :manual"]; });
	[steps addObject:selectQuery];
	[steps addObject:^{ CheckView(@"query restore preference disabled", query, @[@"txprobe-manual"]); }];
	Step(^{ Activate(reload); });
	[steps addObject:^{ CheckView(@"manual menu restores history with automatic query restore disabled", query, all); }];
	Step(^{
		NSMutableString *disk = [NSMutableString string];
		for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:path error:NULL]) {
			[disk appendString:[NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:NULL]];
		}
		if (![disk containsString:TXTLS(@"IRC[qrg-ua]")] || ![disk containsString:TXTLS(@"IRC[d5d-uy]")]) Fail(@"session markers removed from the transcript file");
		if ([disk componentsSeparatedByString:@"txprobe-repeat"].count != 3 || [disk componentsSeparatedByString:@"txprobe-archive"].count != 2) Fail(@"transcript was rewritten");
	});

	__block IRCClient *second;
	__block IRCClientConfig *savedConfig;
	__block IRCChannel *channel;
	NSMutableArray *pages = [NSMutableArray array];
	for (NSUInteger i = 0; i < 125; i++) [pages addObject:[NSString stringWithFormat:@"txprobe-row-%03lu", (unsigned long)i]];
	Step(^{
		IRCClientConfigMutable *other = [IRCClientConfigMutable new];
		other.connectionName = @"Second network";
		other.channelList = @[[IRCChannelConfig seedWithName:@"#history"]];
		NSString *network = [NSString stringWithFormat:@"%@ (%@)", other.connectionName, [other.uniqueIdentifier substringToIndex:5]];
		NSString *base = [folder.path stringByAppendingPathComponent:network];
		for (NSString *relative in @[@"Console", @"Channels/#history"]) {
			NSString *directory = [base stringByAppendingPathComponent:relative];
			[NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
			NSMutableString *records = [NSMutableString string];
			[records appendFormat:@"[2020-01-01T09:00:00+0000] %@\n", TXTLS(@"IRC[qrg-ua]")];
			for (NSString *token in pages) [records appendFormat:@"[2020-01-01T10:00:00+0000] %@\n", token];
			[records appendFormat:@"[2020-01-01T10:30:00+0000] %@\n", TXTLS(@"IRC[d5d-uy]")];
			Write(records, [directory stringByAppendingPathComponent:@"2020-01-01.txt"]);
		}
		savedConfig = [other copy];
		second = [master.world createClientWithConfig:savedConfig];
		channel = [second findChannel:@"#history"];
		[master.mainWindow select:second];
	});
	NSArray *newest = [pages subarrayWithRange:NSMakeRange(25, 100)];
	[steps addObject:^{ CheckView(@"console restores its newest page", second, newest); }];
	Step(^{ [master.mainWindow select:channel]; });
	[steps addObject:^{ CheckView(@"channel restores independently of query preference", channel, newest); }];
	Step(^{ [channel.viewController.backingView evaluateJavaScript:@"_MessageBuffer.loadMessagesDuringScroll(true)"]; });
	[steps addObject:^{ CheckView(@"scrolling restores all 125 lines in order", channel, pages); }];
	Step(^{
		[master.world destroyClient:second];
		second = [master.world createClientWithConfig:savedConfig];
		channel = [second findChannel:@"#history"];
		[master.mainWindow select:second];
	});
	[steps addObject:^{ CheckView(@"reopened console restores its transcript", second, newest); }];
	Step(^{ [master.mainWindow select:channel]; });
	[steps addObject:^{ CheckView(@"reopened channel restores its transcript", channel, newest); }];
	Step(^{
		[master.world destroyClient:second];
		[RZUserDefaults() setBool:NO forKey:@"ReloadScrollbackOnLaunch"];
		second = [master.world createClientWithConfig:savedConfig];
		channel = [second findChannel:@"#history"];
		[master.mainWindow select:second];
	});
	[steps addObject:^{ CheckView(@"disabled scrollback restore leaves the console empty", second, @[]); }];
	Step(^{ [master.mainWindow select:channel]; });
	[steps addObject:^{ CheckView(@"disabled scrollback restore leaves the channel empty", channel, @[]); }];
	/* Simulate both representations written by the previous importer. Put a
	   marker on each side of a real entry to exercise paging in both directions. */
	__block BOOL legacyChecked = NO;
	Step(^{
		TVCLogControllerHistoricLogFile *history = TVCLogControllerHistoricLogSharedInstance();
		IRCChannel *oldQuery = [master.world createPrivateMessage:@"LegacyCache" onClient:client];
		for (NSArray *record in @[@[@"first", @"", @"txprobe-first"], @[@"start", @"", TXTLS(@"IRC[qrg-ua]")],
								  @[@"middle", @"", @"txprobe-middle"], @[@"end", @"-----------", @"End Session -------------"],
								  @[@"last", @"", @"txprobe-last"]]) {
			NSString *nick = record[1];
			TVCLogLine *line = [TVCLogLine transcriptLineWithIdentifier:[@"transcript-" stringByAppendingString:record[0]]
				date:[NSDate date] messageBody:record[2] nickname:nick.length ? nick : nil lineType:nick.length ? TVCLogLineTypeNotice : TVCLogLineTypeDebug];
			[history writeNewEntryWithLogLine:line forItem:oldQuery];
		}
		[history fetchEntriesForItem:oldQuery beforeUniqueIdentifier:@"transcript-last" fetchLimit:2 limitToDate:nil withCompletionBlock:^(NSArray *before) {
			if (![[before valueForKey:@"messageBody"] isEqual:@[@"txprobe-first", @"txprobe-middle"]]) Fail(@"legacy markers in backward page");
			[history fetchEntriesForItem:oldQuery afterUniqueIdentifier:@"transcript-first" fetchLimit:2 limitToDate:nil withCompletionBlock:^(NSArray *after) {
				if (![[after valueForKey:@"messageBody"] isEqual:@[@"txprobe-middle", @"txprobe-last"]]) Fail(@"legacy markers in forward page");
				dispatch_async(dispatch_get_main_queue(), ^{ legacyChecked = YES; });
			}];
		}];
	});
	[steps addObject:^{ Poll(@"legacy cached markers are skipped without shortening pages", ^{ return legacyChecked; }); }];
	Advance();
}
