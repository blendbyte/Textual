/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2010 - 2018 Codeux Software, LLC & respective contributors.
 *       Please see Acknowledgements.pdf for additional information.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 *
 *  * Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *  * Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 *  * Neither the name of Textual, "Codeux Software, LLC", nor the
 *    names of its contributors may be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
 * ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
 * DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
 * OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
 * HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
 * OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
 * SUCH DAMAGE.
 *
 *********************************************************************** */

#import "HLSHistoricLogProtocol.h"

#import "TXMasterController.h"
#import "IRCTreeItem.h"
#import "NSStringHelper.h"
#import "IRCWorld.h"
#import "TDCAlert.h"
#import "TLOLocalization.h"
#import "TLOTranscriptHistory.h"
#import "TPCPathInfo.h"
#import "TPCPreferencesLocalPrivate.h"
#import "TPCPreferencesUserDefaults.h"
#import "TVCLogControllerPrivate.h"
#import "TVCLogLinePrivate.h"
#import "TVCLogLineXPCPrivate.h"
#import "TVCLogControllerHistoricLogFilePrivate.h"

NS_ASSUME_NONNULL_BEGIN

@interface TVCLogControllerHistoricLogFile ()
@property (nonatomic, assign, readwrite) BOOL isSaving;
@property (nonatomic, assign, readwrite) BOOL isTerminating;
@property (nonatomic, assign, readwrite) BOOL processLoaded;
@property (nonatomic, assign, readwrite) BOOL processLoading;
@property (nonatomic, strong) NSXPCConnection *serviceConnection;
@property (nonatomic, assign) BOOL connectionInvalidatedVoluntarily;
@property (nonatomic, assign) BOOL connectionInvalidatedErrorDialogDisplayed;
@property (nonatomic, copy, nullable) NSError *lastServiceConnectionError;
@end

@implementation TVCLogControllerHistoricLogFile

+ (TVCLogControllerHistoricLogFile *)sharedInstance
{
	static id sharedSelf = nil;

	static dispatch_once_t onceToken;

	dispatch_once(&onceToken, ^{
		sharedSelf = [[self alloc] init];
	});

	return sharedSelf;
}

#pragma mark -
#pragma mark Save Path

- (NSString *)databaseSavePath
{
	return [TPCPathInfo groupContainerApplicationCaches];
}

#pragma mark -
#pragma mark Construction

- (void)warmProcessIfNeeded
{
	if (self.processLoading || self.processLoaded) {
		return;
	}

	LogToConsoleDebug("Warming process...");

	self.processLoading = YES;

	[self connectToService];

	[self openDatabase];

	[self resetMaximumLineCount];
}

- (void)invalidateProcess
{
	if (self.processLoading == NO && self.processLoaded == NO) {
		return;
	}

	LogToConsoleDebug("Invalidating process...");

	self.connectionInvalidatedVoluntarily = YES;

	[self.serviceConnection invalidate];
}

- (void)openDatabase
{
	[[self remoteObjectProxyWithErrorHandler:^(NSError *error) {
		self.processLoading = NO;
		self.processLoaded = NO;

		LogToConsoleError("Failed to communicate with process to open database");
	}] openDatabaseInDirectory:[self databaseSavePath] withCompletionBlock:^(BOOL success) {
		if (success) {
			LogToConsoleDebug("Successfully opened database");
		} else {
			LogToConsoleError("Failed to open database");
		}

		self.processLoading = NO;
		self.processLoaded = success;
	}];
}

- (void)connectToService
{
	NSXPCConnection *serviceConnection = [[NSXPCConnection alloc] initWithServiceName:@"com.codeux.app-utilities.Textual-ScrollbackHistoryManager"];

	NSXPCInterface *remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(HLSHistoricLogServerProtocol)];

	SEL insert = @selector(insertTranscriptLines:beforeEntries:forView:beforeDate:withCompletionBlock:);
	[remoteObjectInterface setClasses:[NSSet setWithObjects:NSArray.class, TVCLogLineXPC.class, nil] forSelector:insert argumentIndex:0 ofReply:NO];
	[remoteObjectInterface setClasses:[NSSet setWithObjects:NSArray.class, NSString.class, nil] forSelector:insert argumentIndex:1 ofReply:NO];

	[remoteObjectInterface setClasses:[NSSet setWithObjects:[NSArray class], [TVCLogLineXPC class], nil]
						  forSelector:@selector(fetchEntriesForView:ascending:fetchLimit:limitToDate:withCompletionBlock:)
						argumentIndex:0
							  ofReply:YES];

	[remoteObjectInterface setClasses:[NSSet setWithObjects:[NSArray class], [TVCLogLineXPC class], nil]
						  forSelector:@selector(fetchEntriesForView:withUniqueIdentifier:beforeFetchLimit:afterFetchLimit:limitToDate:withCompletionBlock:)
						argumentIndex:0
							  ofReply:YES];

	[remoteObjectInterface setClasses:[NSSet setWithObjects:[NSArray class], [TVCLogLineXPC class], nil]
						  forSelector:@selector(fetchEntriesForView:beforeUniqueIdentifier:fetchLimit:limitToDate:withCompletionBlock:)
						argumentIndex:0
							  ofReply:YES];

	[remoteObjectInterface setClasses:[NSSet setWithObjects:[NSArray class], [TVCLogLineXPC class], nil]
						  forSelector:@selector(fetchEntriesForView:afterUniqueIdentifier:fetchLimit:limitToDate:withCompletionBlock:)
						argumentIndex:0
							  ofReply:YES];

	[remoteObjectInterface setClasses:[NSSet setWithObjects:[NSArray class], [TVCLogLineXPC class], nil]
						  forSelector:@selector(fetchEntriesForView:afterUniqueIdentifier:beforeUniqueIdentifier:fetchLimit:withCompletionBlock:)
						argumentIndex:0
							  ofReply:YES];

	serviceConnection.remoteObjectInterface = remoteObjectInterface;

	NSXPCInterface *exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(HLSHistoricLogClientProtocol)];

	serviceConnection.exportedInterface = exportedInterface;

	serviceConnection.exportedObject = self;

	serviceConnection.interruptionHandler = ^{
		[self interruptionHandler];

		LogToConsole("Interruption handler called");
	};

	serviceConnection.invalidationHandler = ^{
		[self invalidationHandler];

		LogToConsole("Invalidation handler called");
	};

	[serviceConnection resume];

	self.serviceConnection = serviceConnection;
}

- (void)interruptionHandler
{
	[self invalidateProcess];
}

- (void)invalidationHandler
{
	self.serviceConnection = nil;

	[self resetContext];

	if (self.connectionInvalidatedVoluntarily) {
		self.connectionInvalidatedVoluntarily = NO;

		return;
	}

	/* Error dialog is purposely only ever shown once */
	if (self.connectionInvalidatedErrorDialogDisplayed == NO) {
		self.connectionInvalidatedErrorDialogDisplayed = YES;
	} else {
		return;
	}

	NSString *lastErrorMessage = self.lastServiceConnectionError.localizedDescription;

	if (lastErrorMessage == nil) {
		lastErrorMessage = @"";
	} else {
		lastErrorMessage = TXTLS(@"Prompts[nlz-um]", lastErrorMessage);
	}

	[TDCAlert alertWithMessage:lastErrorMessage
						 title:TXTLS(@"Prompts[h99-3q]")
				 defaultButton:TXTLS(@"Prompts[c7s-dq]")
			   alternateButton:nil];
}

- (void)resetContext
{
	self.isSaving = NO;

	self.processLoading = NO;
	self.processLoaded = NO;
}

- (void)resetMaximumLineCount
{
	NSUInteger maximumLineCount = [TPCPreferences scrollbackSaveLimit];

	[[self remoteObjectProxy] setMaximumLineCount:maximumLineCount];
}

- (void)prepareForApplicationTermination
{
	self.isTerminating = YES;

	[self saveData];
}

#pragma mark -
#pragma mark Private API

- (id <HLSHistoricLogServerProtocol>)remoteObjectProxy
{
	return [self remoteObjectProxyWithErrorHandler:nil];
}

- (id <HLSHistoricLogServerProtocol>)remoteObjectProxyWithErrorHandler:(void (^ _Nullable)(NSError *error))handler
{
	return [self.serviceConnection remoteObjectProxyWithErrorHandler:^(NSError *error) {
		self.lastServiceConnectionError = error;

		LogToConsoleError("Error occurred while communicating with service: %{public}@",
			error.localizedDescription);

		if (handler) {
			handler(error);
		}
	}];
}

#pragma mark -
#pragma mark Public API

- (NSArray<TVCLogLine *> *)_logLinesFromXPCObjects:(NSArray<TVCLogLineXPC *> *)xpcObjects
{
	NSParameterAssert(xpcObjects != nil);

	NSMutableArray *logLines = [NSMutableArray arrayWithCapacity:xpcObjects.count];

	for (TVCLogLineXPC *xpcObject in xpcObjects) {
		TVCLogLine *logLine = [TVCLogLine logLineFromXPCObject:xpcObject];

		if (logLine == nil) {
			LogToConsoleError("Failed to initialize object %{public}@. Corrupt data?", xpcObject.description);

			continue;
		}

		if (![TLOTranscriptHistory isCachedSessionMarker:logLine]) {
			[logLines addObject:logLine];
		}
	}

	return [logLines copy];
}

/* Old caches can contain session markers. Fill the requested page with
   visible rows so WebKit can still scroll past a page containing markers. */
- (void)completeHistoryPage:(NSArray<TVCLogLineXPC *> *)page
					forItem:(IRCTreeItem *)item
					  after:(BOOL)after
				 fetchLimit:(NSUInteger)limit
				limitToDate:(nullable NSDate *)date
				 completion:(void (^)(NSArray<TVCLogLine *> *))completion
{
	NSArray *lines = [self _logLinesFromXPCObjects:page];
	if (limit == 0 || page.count < limit || lines.count == limit) {
		completion(lines);
		return;
	}

	NSUInteger missing = limit - lines.count;
	if (after) {
		[self fetchEntriesForItem:item afterUniqueIdentifier:page.lastObject.uniqueIdentifier
			fetchLimit:missing limitToDate:date withCompletionBlock:^(NSArray *later) {
				completion([lines arrayByAddingObjectsFromArray:later]);
			}];
	} else {
		[self fetchEntriesForItem:item beforeUniqueIdentifier:page.firstObject.uniqueIdentifier
			fetchLimit:missing limitToDate:date withCompletionBlock:^(NSArray *earlier) {
				completion([earlier arrayByAddingObjectsFromArray:lines]);
			}];
	}
}

- (void)fetchEntriesForItem:(IRCTreeItem *)item
				  ascending:(BOOL)ascending
				  fetchLimit:(NSUInteger)fetchLimit
				 limitToDate:(nullable NSDate *)limitToDate
		 withCompletionBlock:(void (^)(NSArray<TVCLogLine *> *entries))completionBlock
{
	[self warmProcessIfNeeded];

	__weak typeof(self) weakSelf = self;

	[[self remoteObjectProxyWithErrorHandler:^(NSError *error) { completionBlock(@[]); }] fetchEntriesForView:item.uniqueIdentifier
										ascending:ascending
									   fetchLimit:fetchLimit
									  limitToDate:limitToDate
							  withCompletionBlock:^(NSArray<TVCLogLineXPC *> *entries) {
								  NSArray *ordered = ascending ? entries : entries.reverseObjectEnumerator.allObjects;
								  [weakSelf completeHistoryPage:ordered forItem:item after:ascending fetchLimit:fetchLimit
													limitToDate:limitToDate completion:^(NSArray *lines) {
									  completionBlock(ascending ? lines : lines.reverseObjectEnumerator.allObjects);
								  }];
							  }];
}

- (void)fetchEntriesForItem:(IRCTreeItem *)item
	   withUniqueIdentifier:(NSString *)uniqueId
		   beforeFetchLimit:(NSUInteger)fetchLimitBefore
			afterFetchLimit:(NSUInteger)fetchLimitAfter
				limitToDate:(nullable NSDate *)limitToDate
		withCompletionBlock:(void (^)(NSArray<TVCLogLine *> *entries))completionBlock
{
	[self warmProcessIfNeeded];

	__weak typeof(self) weakSelf = self;

	[[self remoteObjectProxy] fetchEntriesForView:item.uniqueIdentifier
							 withUniqueIdentifier:uniqueId
								 beforeFetchLimit:fetchLimitBefore
								  afterFetchLimit:fetchLimitAfter
									  limitToDate:limitToDate
							  withCompletionBlock:^(NSArray<TVCLogLineXPC *> *entries) {
								  NSArray *logLines = [weakSelf _logLinesFromXPCObjects:entries];

								  completionBlock(logLines);
							  }];
}

- (void)fetchEntriesForItem:(IRCTreeItem *)item
	 beforeUniqueIdentifier:(NSString *)uniqueId
				 fetchLimit:(NSUInteger)fetchLimit
				limitToDate:(nullable NSDate *)limitToDate
		withCompletionBlock:(void (^)(NSArray<TVCLogLine *> *entries))completionBlock
{
	[self warmProcessIfNeeded];

	__weak typeof(self) weakSelf = self;

	[[self remoteObjectProxy] fetchEntriesForView:item.uniqueIdentifier
						   beforeUniqueIdentifier:uniqueId
									   fetchLimit:fetchLimit
									  limitToDate:limitToDate
							  withCompletionBlock:^(NSArray<TVCLogLineXPC *> *entries) {
								  [weakSelf completeHistoryPage:entries forItem:item after:NO fetchLimit:fetchLimit
													limitToDate:limitToDate completion:completionBlock];
							  }];
}

- (void)fetchEntriesForItem:(IRCTreeItem *)item
	  afterUniqueIdentifier:(NSString *)uniqueId
				 fetchLimit:(NSUInteger)fetchLimit
				limitToDate:(nullable NSDate *)limitToDate
		withCompletionBlock:(void (^)(NSArray<TVCLogLine *> *entries))completionBlock
{
	[self warmProcessIfNeeded];

	__weak typeof(self) weakSelf = self;

	[[self remoteObjectProxy] fetchEntriesForView:item.uniqueIdentifier
						   afterUniqueIdentifier:uniqueId
									   fetchLimit:fetchLimit
									  limitToDate:limitToDate
							  withCompletionBlock:^(NSArray<TVCLogLineXPC *> *entries) {
								  [weakSelf completeHistoryPage:entries forItem:item after:YES fetchLimit:fetchLimit
													limitToDate:limitToDate completion:completionBlock];
							  }];
}

- (void)fetchEntriesForItem:(IRCTreeItem *)item
	  afterUniqueIdentifier:(NSString *)uniqueIdAfter
	 beforeUniqueIdentifier:(NSString *)uniqueIdBefore
				 fetchLimit:(NSUInteger)fetchLimit
		withCompletionBlock:(void (^)(NSArray<TVCLogLine *> *entries))completionBlock
{
	[self warmProcessIfNeeded];

	__weak typeof(self) weakSelf = self;

	[[self remoteObjectProxy] fetchEntriesForView:item.uniqueIdentifier
							afterUniqueIdentifier:uniqueIdAfter
						   beforeUniqueIdentifier:uniqueIdBefore
									   fetchLimit:fetchLimit
							  withCompletionBlock:^(NSArray<TVCLogLineXPC *> *entries) {
								  NSArray *logLines = [weakSelf _logLinesFromXPCObjects:entries];

								  completionBlock(logLines);
							  }];
}

- (void)saveData
{
	if (self.isTerminating) {
		if (self.processLoaded == NO && self.processLoading == NO) {
			return;
		}
	}

	if (self.isSaving == NO) {
		self.isSaving = YES;
	} else {
		LogToConsoleDebug("Cancelled save because a save is already saving");

		return;
	}

	[self warmProcessIfNeeded];

	/* Quitting waits until isSaving is NO, so a failed call clears it too */
	[[self remoteObjectProxyWithErrorHandler:^(NSError *error) {
		self.isSaving = NO;
	}] saveDataWithCompletionBlock:^{
		self.isSaving = NO;

		if (self.isTerminating) {
			[self invalidateProcess];
		}
	}];
}

- (void)forgetItem:(IRCTreeItem *)item
{
	[self warmProcessIfNeeded];

	[[self remoteObjectProxy] forgetView:item.uniqueIdentifier];
}

- (void)resetDataForItem:(IRCTreeItem *)item
{
	[self warmProcessIfNeeded];

	[[self remoteObjectProxy] resetDataForView:item.uniqueIdentifier];
}

/* Transcripts have second precision and no message ID. Match occurrences,
   newest first, so a repeated message remains a distinct occurrence. */
static NSArray *TranscriptKey(TVCLogLine *line, BOOL console)
{
	NSString *nick = (console ? nil : line.nickname);
	NSUInteger type = line.lineType;
	if (nick == nil) type = TVCLogLineTypeDebug;
	else if (type != TVCLogLineTypeAction && type != TVCLogLineTypeNotice) type = TVCLogLineTypePrivateMessage;
	return @[@((int64_t)floor(line.receivedAt.timeIntervalSince1970)), @(type), nick ?: @"", line.messageBody.stripIRCEffects];
}

- (void)mergeTranscriptLines:(NSArray<TVCLogLine *> *)transcript
				 withCache:(NSArray<TVCLogLine *> *)cached
				  pending:(NSArray<TVCLogLine *> *)pending
				  forItem:(IRCTreeItem *)item
			   beforeDate:(NSDate *)date
			   ifCurrent:(BOOL (^)(void))ifCurrent
			   completion:(void (^)(void))completion
{
	BOOL console = item.associatedChannel == nil;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		NSMutableSet *knownIDs = [NSMutableSet set];
		NSMutableDictionary<NSString *, NSNumber *> *positions = [NSMutableDictionary dictionary];
		[cached enumerateObjectsUsingBlock:^(TVCLogLine *line, NSUInteger index, BOOL *stop) {
			positions[line.uniqueIdentifier] = @(index);
		}];
		NSMutableDictionary<NSArray *, NSMutableArray<TVCLogLine *> *> *matches = [NSMutableDictionary dictionary];
		for (TVCLogLine *line in [cached arrayByAddingObjectsFromArray:pending]) {
			if ([knownIDs containsObject:line.uniqueIdentifier]) continue;
			[knownIDs addObject:line.uniqueIdentifier];
			if (line.isTranscriptLine) continue;
			NSArray *key = TranscriptKey(line, console);
			if (matches[key] == nil) matches[key] = [NSMutableArray array];
			[matches[key] addObject:line];
		}

		NSMutableArray *insert = [NSMutableArray array];
		NSMutableArray *anchors = [NSMutableArray array];
		NSInteger cursor = (NSInteger)cached.count - 1;
		NSString *anchor = @"";
		for (TVCLogLine *line in transcript.reverseObjectEnumerator) {
			while (cursor >= 0 && [cached[cursor].receivedAt timeIntervalSince1970] >= floor(line.receivedAt.timeIntervalSince1970) + 1) {
				anchor = cached[cursor--].uniqueIdentifier;
			}
			if ([knownIDs containsObject:line.uniqueIdentifier]) {
				anchor = line.uniqueIdentifier;
				cursor = MIN(cursor, positions[anchor].integerValue - 1);
				continue;
			}
			NSMutableArray *occurrences = matches[TranscriptKey(line, console)];
			TVCLogLine *native = occurrences.lastObject;
			if (native) {
				anchor = native.uniqueIdentifier;
				if (positions[anchor]) cursor = MIN(cursor, positions[anchor].integerValue - 1);
				[occurrences removeLastObject];
				continue;
			}
			[insert addObject:[line xpcObjectForTreeItem:item]];
			[anchors addObject:anchor];
		}

		dispatch_async(dispatch_get_main_queue(), ^{
			if (!ifCurrent() || insert.count == 0) {
				completion();
				return;
			}
			[[self remoteObjectProxyWithErrorHandler:^(NSError *error) { completion(); }]
			 insertTranscriptLines:insert.reverseObjectEnumerator.allObjects
			 beforeEntries:anchors.reverseObjectEnumerator.allObjects
			 forView:item.uniqueIdentifier beforeDate:date withCompletionBlock:completion];
		});
	});
}

- (void)writeNewEntryWithLogLine:(TVCLogLine *)logLine forItem:(IRCTreeItem *)item
{
	[self warmProcessIfNeeded];

	TVCLogLineXPC *newEntry = [logLine xpcObjectForTreeItem:item];

	[[self remoteObjectProxy] writeLogLine:newEntry];
}

#pragma mark -
#pragma mark Private API (Client)

- (void)willDeleteUniqueIdentifiers:(NSArray<NSString *> *)uniqueIdentifiers
							 inView:(NSString *)viewId
{
	IRCTreeItem *item = [worldController() findItemWithId:viewId];

	if (item == nil) {
		return;
	}

	[item.viewController notifyHistoricLogWillDeleteLines:uniqueIdentifiers];
}

@end

NS_ASSUME_NONNULL_END
