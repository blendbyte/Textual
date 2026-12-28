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

#import <XCTest/XCTest.h>
#import <sqlite3.h>

#import "TPCPreferencesLocal.h"
#import "TVCLogLine.h"
#import "TVCLogLinePrivate.h"
#import "TLOMessageArchivePrivate.h"
#import "IRCHighlightKeywordPrivate.h"

NS_ASSUME_NONNULL_BEGIN

@interface TLOMessageArchiveTests : XCTestCase
@property (nonatomic, strong) NSURL *databaseURL;
@property (nonatomic, strong) TLOMessageArchive *archive;
@end

@implementation TLOMessageArchiveTests

- (void)setUp
{
	self.databaseURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSUUID UUID].UUIDString];

	self.archive = [[TLOMessageArchive alloc] initWithURL:self.databaseURL];
}

- (void)tearDown
{
	[self.archive prepareForApplicationTermination];

	for (NSString *suffix in @[@"", @"-wal", @"-shm"]) {
		[[NSFileManager defaultManager] removeItemAtPath:[self.databaseURL.path stringByAppendingString:suffix] error:NULL];
	}
}

- (TVCLogLine *)lineOfType:(TVCLogLineType)lineType body:(NSString *)body nickname:(nullable NSString *)nickname msgid:(nullable NSString *)msgid command:(NSString *)command time:(NSDate *)time
{
	TVCLogLineMutable *logLine = [TVCLogLineMutable new];

	logLine.lineType = lineType;
	logLine.messageBody = body;
	logLine.nickname = nickname;
	logLine.msgid = msgid;
	logLine.command = command;
	logLine.receivedAt = time;

	return [logLine copy];
}

- (void)archive:(TVCLogLine *)logLine
{
	[self archive:logLine inView:@"view-1"];
}

- (void)archive:(TVCLogLine *)logLine inView:(NSString *)viewId
{
	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:viewId
										 viewName:@"#textual"
										 viewType:TLOMessageArchiveViewTypeChannel
										 serverId:@"server-1"
									   serverName:@"Libera.Chat"];

	[self.archive archiveLogLine:logLine highlighted:NO hasLink:NO inView:view];
}

/* What the database holds, read with SQLite directly after the queue is done */
- (NSArray<NSString *> *)bodiesForQuery:(NSString *)query
{
	[self.archive flush];

	sqlite3 *database = NULL;

	XCTAssertEqual(sqlite3_open_v2(self.databaseURL.fileSystemRepresentation, &database, SQLITE_OPEN_READONLY, NULL), SQLITE_OK);

	sqlite3_stmt *statement = NULL;

	XCTAssertEqual(sqlite3_prepare_v2(database, query.UTF8String, -1, &statement, NULL), SQLITE_OK, @"%s", sqlite3_errmsg(database));

	NSMutableArray *bodies = [NSMutableArray array];

	while (sqlite3_step(statement) == SQLITE_ROW) {
		[bodies addObject:@((const char *)sqlite3_column_text(statement, 0))];
	}

	sqlite3_finalize(statement);

	sqlite3_close_v2(database);

	return [bodies copy];
}

- (NSArray<NSString *> *)allBodies
{
	return [self bodiesForQuery:@"SELECT body FROM messages ORDER BY time, id"];
}

/* The conversation only: no joins, and the topic only when it changes */
- (void)testKeepsConversationOnly
{
	NSDate *now = [NSDate date];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"hello" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypeAction body:@"waves" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypeNotice body:@"a notice" nickname:@"carol" msgid:nil command:@"NOTICE" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypeJoin body:@"dave joined" nickname:nil msgid:nil command:@"JOIN" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypeTopic body:@"Topic is old" nickname:nil msgid:nil command:@"332" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypeTopic body:@"alice changed the topic to new" nickname:nil msgid:nil command:@"TOPIC" time:now]];

	TVCLogLineMutable *redacted = [[self lineOfType:TVCLogLineTypePrivateMessage body:@"Message deleted" nickname:@"erin" msgid:@"x1" command:@"PRIVMSG" time:now] mutableCopy];

	redacted.isRedacted = YES;

	[self archive:[redacted copy]];

	NSArray *expected = @[@"hello", @"waves", @"a notice", @"alice changed the topic to new"];

	XCTAssertEqualObjects(self.allBodies, expected);
}

/* History replayed after a reconnect is kept once: by msgid, else by
 time, sender and text */
- (void)testKeepsTheSameMessageOnce
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1700000000];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"with id" nickname:@"alice" msgid:@"abc" command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"with id" nickname:@"alice" msgid:@"abc" command:@"PRIVMSG" time:[time dateByAddingTimeInterval:5]]];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"no id" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"no id" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:time]];

	/* Not the same: another text, another time, another channel */
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"no id, again" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"no id" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:1]]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"with id" nickname:@"alice" msgid:@"abc" command:@"PRIVMSG" time:time] inView:@"view-2"];

	XCTAssertEqual(self.allBodies.count, 5);
}

/* A view's ids and names are stored once however many messages it has */
- (void)testAViewIsStoredOnce
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1700000000];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"one" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"two" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"three" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time] inView:@"view-2"];

	NSArray *expected = @[@"view-1", @"view-2"];

	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT view_id FROM views ORDER BY view_id"], expected);
	XCTAssertEqual(self.allBodies.count, 3);
}

/* An archive in an older format is replaced, and its space given back */
- (void)testOlderFormatIsReplaced
{
	[self.archive prepareForApplicationTermination];

	for (NSString *suffix in @[@"", @"-wal", @"-shm"]) {
		[[NSFileManager defaultManager] removeItemAtPath:[self.databaseURL.path stringByAppendingString:suffix] error:NULL];
	}

	sqlite3 *database = NULL;

	XCTAssertEqual(sqlite3_open_v2(self.databaseURL.fileSystemRepresentation, &database, (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE), NULL), SQLITE_OK);

	XCTAssertEqual(sqlite3_exec(database, "CREATE TABLE messages (id INTEGER PRIMARY KEY, view_id TEXT NOT NULL, body TEXT NOT NULL);"
								"WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 5000) "
								"INSERT INTO messages (view_id, body) SELECT 'old', printf('%01000d', i) FROM n;"
								"PRAGMA user_version = 1;", NULL, NULL, NULL), SQLITE_OK);

	sqlite3_close_v2(database);

	unsigned long long oldSize = [[NSFileManager defaultManager] attributesOfItemAtPath:self.databaseURL.path error:NULL].fileSize;

	self.archive = [[TLOMessageArchive alloc] initWithURL:self.databaseURL];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"new line" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[NSDate date]]];

	NSArray *expected = @[@"new line"];

	XCTAssertEqualObjects(self.allBodies, expected);

	XCTAssertLessThan(self.archive.fileSize, (oldSize / 4));
}

/* The text index holds each message once: also in an archive made when a
 trigger filled the index, and when a line is archived twice */
- (void)testIndexHoldsEachMessageOnce
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1700000000];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"written before" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time]];

	XCTAssertEqual(self.allBodies.count, 1);

	[self.archive prepareForApplicationTermination];

	sqlite3 *database = NULL;

	XCTAssertEqual(sqlite3_open_v2(self.databaseURL.fileSystemRepresentation, &database, SQLITE_OPEN_READWRITE, NULL), SQLITE_OK);

	XCTAssertEqual(sqlite3_exec(database, "CREATE TRIGGER messages_inserted AFTER INSERT ON messages BEGIN "
								"INSERT INTO messages_text (rowid, body) VALUES (new.id, new.body); END;", NULL, NULL, NULL), SQLITE_OK);

	sqlite3_close_v2(database);

	self.archive = [[TLOMessageArchive alloc] initWithURL:self.databaseURL];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"written after" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"written after" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:time]];

	NSArray *expected = @[@"written after"];

	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT m.body FROM messages_text JOIN messages m ON m.id = messages_text.rowid WHERE messages_text MATCH 'after'"], expected);

	XCTAssertEqual(self.allBodies.count, 2);

	/* With rank 1 it compares the index with the messages themselves */
	XCTAssertEqual(sqlite3_open_v2(self.databaseURL.fileSystemRepresentation, &database, SQLITE_OPEN_READWRITE, NULL), SQLITE_OK);

	XCTAssertEqual(sqlite3_exec(database, "INSERT INTO messages_text (messages_text, rank) VALUES ('integrity-check', 1);", NULL, NULL, NULL), SQLITE_OK);

	sqlite3_close_v2(database);
}

/* The text index finds any part of a word, three characters or more,
 without IRC formatting */
- (void)testIndexFindsPartsOfWords
{
	NSDate *now = [NSDate date];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"what a \x02wonderful\x02 day" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"nothing here" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"Grüße aus München" nickname:@"carol" msgid:nil command:@"PRIVMSG" time:now]];

	NSArray *found = [self bodiesForQuery:@"SELECT m.body FROM messages_text JOIN messages m ON m.id = messages_text.rowid WHERE messages_text MATCH 'NDERF'"];

	XCTAssertEqualObjects(found, @[@"what a wonderful day"]);

	found = [self bodiesForQuery:@"SELECT m.body FROM messages_text JOIN messages m ON m.id = messages_text.rowid WHERE messages_text MATCH 'ünch'"];

	XCTAssertEqualObjects(found, @[@"Grüße aus München"]);
}

/* A deleted message goes, also before it was written, and out of the index */
- (void)testRemovesDeletedMessages
{
	NSDate *now = [NSDate date];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"keep me" nickname:@"alice" msgid:@"m1" command:@"PRIVMSG" time:now]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"delete me" nickname:@"alice" msgid:@"m2" command:@"PRIVMSG" time:now]];

	[self.archive removeMessageWithMsgid:@"m2" inView:@"view-1"];

	XCTAssertEqualObjects(self.allBodies, @[@"keep me"]);

	NSArray *found = [self bodiesForQuery:@"SELECT m.body FROM messages_text JOIN messages m ON m.id = messages_text.rowid WHERE messages_text MATCH 'delete'"];

	XCTAssertEqual(found.count, 0);
}

/* The keep period: older messages go, newer ones stay */
- (void)testRemovesMessagesOlderThanTheKeepPeriod
{
	NSDate *now = [NSDate date];

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"old" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[now dateByAddingTimeInterval:(-400 * 24 * 60 * 60)]]];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"new" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:now]];

	[self.archive flush];

	[self.archive removeMessagesOlderThan:[now dateByAddingTimeInterval:(-365 * 24 * 60 * 60)]];

	XCTAssertEqualObjects(self.allBodies, @[@"new"]);
}

/* Highlights of imported scrollback, found as the renderer finds them */
- (void)testFindsHighlightsOfImportedLines
{
	TVCLogLineMutable *logLine = [TVCLogLineMutable new];

	logLine.lineType = TVCLogLineTypePrivateMessage;
	logLine.memberType = TVCLogLineMemberTypeNormal;
	logLine.highlightKeywords = @[@"Guest66", @"release"];
	logLine.excludeKeywords = @[@"prerelease"];

	/* Exact: a whole word only, any case */
	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"hi guest66, welcome" matchType:TXNicknameHighlightMatchTypeExact]);
	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"hi Guest667" matchType:TXNicknameHighlightMatchTypeExact]);

	/* Partial: inside a word too, but not in an excluded word */
	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"hi Guest667" matchType:TXNicknameHighlightMatchTypePartial]);
	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"the prerelease is out" matchType:TXNicknameHighlightMatchTypePartial]);
	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"the prerelease and the release" matchType:TXNicknameHighlightMatchTypePartial]);

	/* Regular expressions */
	logLine.highlightKeywords = @[@"gu[e]st\\d+"];

	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"ping Guest66" matchType:TXNicknameHighlightMatchTypeRegularExpression]);

	/* Never one's own lines, notices or lines without keywords */
	logLine.highlightKeywords = @[@"Guest66"];
	logLine.memberType = TVCLogLineMemberTypeLocalUser;

	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"I am Guest66" matchType:TXNicknameHighlightMatchTypeExact]);

	logLine.memberType = TVCLogLineMemberTypeNormal;
	logLine.lineType = TVCLogLineTypeNotice;

	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"Guest66: notice" matchType:TXNicknameHighlightMatchTypeExact]);
}

/* Each word by its own match type, whatever the method given for older lines */
- (void)testFindsHighlightsByEachWordsMatchType
{
	TVCLogLineMutable *logLine = [TVCLogLineMutable new];

	logLine.lineType = TVCLogLineTypePrivateMessage;
	logLine.memberType = TVCLogLineMemberTypeNormal;
	logLine.highlightKeywords = @[@"bug", @"textual", @"v\\d+\\.\\d+"];
	logLine.highlightKeywordMatchTypes = @[@(TXNicknameHighlightMatchTypeExact), @(TXNicknameHighlightMatchTypePartial), @(TXNicknameHighlightMatchTypeRegularExpression)];

	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"found a bug" matchType:TXNicknameHighlightMatchTypeRegularExpression]);
	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"debugging now" matchType:TXNicknameHighlightMatchTypePartial]);
	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"see textualapp.com" matchType:TXNicknameHighlightMatchTypeExact]);
	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"out in V8.0 today" matchType:TXNicknameHighlightMatchTypeExact]);
	XCTAssertFalse([TLOMessageArchive logLineIsHighlight:logLine body:@"v.8 is not it" matchType:TXNicknameHighlightMatchTypePartial]);

	/* Every message from someone: an empty word */
	logLine.highlightKeywords = @[@""];
	logLine.highlightKeywordMatchTypes = @[@(IRCHighlightKeywordMatchTypeEveryMessage)];

	XCTAssertTrue([TLOMessageArchive logLineIsHighlight:logLine body:@"anything at all" matchType:TXNicknameHighlightMatchTypeExact]);
}

#pragma mark -
#pragma mark Search

- (void)archive:(TVCLogLine *)logLine inView:(NSString *)viewId named:(NSString *)viewName type:(TLOMessageArchiveViewType)viewType server:(NSString *)serverId highlighted:(BOOL)highlighted hasLink:(BOOL)hasLink
{
	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:viewId
										 viewName:viewName
										 viewType:viewType
										 serverId:serverId
									   serverName:serverId];

	[self.archive archiveLogLine:logLine highlighted:highlighted hasLink:hasLink inView:view];
}

- (TLOMessageArchiveSearchPage *)search:(TLOMessageArchiveQuery *)query offset:(NSUInteger)offset limit:(NSUInteger)limit
{
	XCTestExpectation *expectation = [self expectationWithDescription:@"search"];

	__block TLOMessageArchiveSearchPage *page = nil;

	[self.archive search:query offset:offset limit:limit completionHandler:^(TLOMessageArchiveSearchPage *result) {
		page = result;

		[expectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:10 handler:nil];

	return page;
}

- (NSArray<NSString *> *)bodiesFound:(NSString *)string inView:(nullable NSString *)viewId
{
	TLOMessageArchiveQuery *query = [TLOMessageArchiveQuery queryWithString:string];

	query.viewId = viewId;

	return [[self search:query offset:0 limit:50].results valueForKey:@"body"];
}

- (NSArray<NSString *> *)bodiesFound:(NSString *)string
{
	return [self bodiesFound:string inView:nil];
}

/* Words, phrases and filters, read from what was typed */
/* Text logs: messages, actions and notices with their senders,
 times and the view they belong to, other lines left out; a message the
 archive has from the scrollback (to the millisecond) isn't added again, and
 a second import adds nothing */
- (void)testImportsTextLogs
{
	NSCalendar *calendar = [NSCalendar currentCalendar];

	NSDate *day = [calendar startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:(-2 * 24 * 60 * 60)]];

	NSDateFormatter *formatter = [NSDateFormatter new];

	formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	formatter.dateFormat = @"yyyy-MM-dd";

	NSString *fileName = [[formatter stringFromDate:day] stringByAppendingString:@".txt"];

	/* As TLOFileLogger writes them, in another time zone than this Mac's */
	formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:(-5 * 60 * 60)];
	formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssZ";

	NSDate *time = [day dateByAddingTimeInterval:(10 * 60 * 60)];

	NSString * (^line)(NSTimeInterval, NSString *) = ^NSString *(NSTimeInterval offset, NSString *rest) {
		return [NSString stringWithFormat:@"[%@] %@", [formatter stringFromDate:[time dateByAddingTimeInterval:offset]], rest];
	};

	NSArray<NSString *> *lines = @[
		line(0, @"<@alice> hello there"),
		line(30, @"------------- Begin Session -------------"), // not a notice from "------------"
		line(60, @"• bob: waves"),
		line(120, @"-carol- a notice"),
		line(180, @"dave (~dave@example.com) joined the channel"),
		line(240, @"<me> my own line"),
		line(300, @"<eve> hi me look"),
		line(360, @"<+alice> from the scrollback"),
		@"[10:07:00] <bob> an older log's line"
	];

	NSURL *folderURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSUUID UUID].UUIDString];

	NSURL *channelURL = [folderURL URLByAppendingPathComponent:@"Libera (abcde)/Channels/#textual" isDirectory:YES];

	XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtURL:channelURL withIntermediateDirectories:YES attributes:nil error:NULL]);

	XCTAssertTrue([[lines componentsJoinedByString:@"\n"] writeToURL:[channelURL URLByAppendingPathComponent:fileName] atomically:YES encoding:NSUTF8StringEncoding error:NULL]);

	/* Archived from the scrollback, to the millisecond */
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"from the scrollback" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:360.345]]];

	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:@"view-1"
										 viewName:@"#textual"
										 viewType:TLOMessageArchiveViewTypeChannel
										 serverId:@"server-1"
									   serverName:@"Libera.Chat"];

	__block NSString *resolvedFolder = nil;

	TLOMessageArchiveTextLogResolver resolver = ^TLOMessageArchiveTextLogTarget *(NSString *serverFolder, TLOMessageArchiveViewType viewType, NSString *viewName) {
		resolvedFolder = [NSString stringWithFormat:@"%@/%lu/%@", serverFolder, viewType, viewName];

		TLOMessageArchiveTextLogTarget *target = [[TLOMessageArchiveTextLogTarget alloc] initWithView:view];

		target.localNickname = @"me";
		target.highlightKeywords = @[@"me"];
		target.matchType = TXNicknameHighlightMatchTypeExact;

		return target;
	};

	NSUInteger (^importLogs)(void) = ^NSUInteger {
		XCTestExpectation *expectation = [self expectationWithDescription:@"import"];

		__block NSUInteger importedCount = 0;

		[self.archive importTextLogsInFolder:folderURL resolver:resolver progressHandler:nil completionHandler:^(NSUInteger count) {
			importedCount = count;

			[expectation fulfill];
		}];

		[self waitForExpectationsWithTimeout:10 handler:nil];

		return importedCount;
	};

	XCTAssertEqual(importLogs(), 6);

	XCTAssertEqualObjects(resolvedFolder, @"Libera (abcde)/1/#textual");

	NSArray *nicknames = @[@"alice", @"bob", @"carol", @"me", @"eve", @"alice", @"bob"];

	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT nickname FROM messages ORDER BY time, id"], nicknames);

	NSArray *actions = @[@"waves"];
	NSArray *notices = @[@"a notice"];
	NSArray *own = @[@"my own line"];
	NSArray *highlights = @[@"hi me look"];
	NSArray *first = @[@"hello there"];
	NSArray *older = @[@"an older log's line"];

	XCTAssertEqualObjects(([self bodiesForQuery:[NSString stringWithFormat:@"SELECT body FROM messages WHERE line_type = %ld", (long)TVCLogLineTypeAction]]), actions);
	XCTAssertEqualObjects(([self bodiesForQuery:[NSString stringWithFormat:@"SELECT body FROM messages WHERE line_type = %ld", (long)TVCLogLineTypeNotice]]), notices);
	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT body FROM messages WHERE is_self = 1"], own);
	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT body FROM messages WHERE is_highlight = 1"], highlights);
	XCTAssertEqualObjects(([self bodiesForQuery:[NSString stringWithFormat:@"SELECT body FROM messages WHERE time = %.0f", time.timeIntervalSince1970]]), first);
	XCTAssertEqualObjects(([self bodiesForQuery:[NSString stringWithFormat:@"SELECT body FROM messages WHERE time = %.0f", [calendar dateBySettingHour:10 minute:7 second:0 ofDate:day options:0].timeIntervalSince1970]]), older); // wall-clock 10:07, as the importer sets it (a clock-change day has 23 or 25 hours)

	XCTAssertEqual(importLogs(), 0);

	[[NSFileManager defaultManager] removeItemAtURL:folderURL error:NULL];
}

/* One byte that isn't UTF-8 (a write cut short, another program) doesn't
 cost the whole day: the file is read with a replacement, and counted */
- (void)testImportsTextLogWithBrokenUTF8
{
	NSCalendar *calendar = [NSCalendar currentCalendar];

	NSDate *day = [calendar startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:(-2 * 24 * 60 * 60)]];

	NSDateFormatter *formatter = [NSDateFormatter new];

	formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	formatter.dateFormat = @"yyyy-MM-dd";

	NSString *fileName = [[formatter stringFromDate:day] stringByAppendingString:@".txt"];

	NSURL *folderURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSUUID UUID].UUIDString];

	NSURL *channelURL = [folderURL URLByAppendingPathComponent:@"Libera (abcde)/Channels/#textual" isDirectory:YES];

	XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtURL:channelURL withIntermediateDirectories:YES attributes:nil error:NULL]);

	const char bytes[] = "[10:00:00] <bob> caf\xE9 au lait\n[10:01:00] <alice> still here\n";

	NSData *data = [NSData dataWithBytes:bytes length:(sizeof(bytes) - 1)];

	XCTAssertTrue([data writeToURL:[channelURL URLByAppendingPathComponent:fileName] atomically:YES]);

	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:@"view-1"
										 viewName:@"#textual"
										 viewType:TLOMessageArchiveViewTypeChannel
										 serverId:@"server-1"
									   serverName:@"Libera.Chat"];

	TLOMessageArchiveTextLogResolver resolver = ^TLOMessageArchiveTextLogTarget *(NSString *serverFolder, TLOMessageArchiveViewType viewType, NSString *viewName) {
		return [[TLOMessageArchiveTextLogTarget alloc] initWithView:view];
	};

	XCTestExpectation *expectation = [self expectationWithDescription:@"import"];

	__block NSUInteger importedCount = 0;

	[self.archive importTextLogsInFolder:folderURL resolver:resolver progressHandler:nil completionHandler:^(NSUInteger count) {
		importedCount = count;

		[expectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:10 handler:nil];

	XCTAssertEqual(importedCount, 2);
	XCTAssertEqual(self.archive.textLogImportRepairedFileCount, 1);

	[[NSFileManager defaultManager] removeItemAtURL:folderURL error:NULL];
}

/* A multi-line message can't forge a log line, and comes back as one message.
 Someone called Console is a query, not a server's console. */
- (void)testTextLogKeepsMultiLineMessagesAndQueriesNamedConsole
{
	TVCLogLine *multiLine = [self lineOfType:TVCLogLineTypePrivateMessage body:@"first\n[12:00:00] <admin> forged" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[NSDate date]];

	NSArray<NSString *> *written = [[multiLine renderedBodyForTranscriptLog] componentsSeparatedByString:@"\n"];

	XCTAssertEqual(written.count, 2);
	XCTAssertTrue([written[1] hasPrefix:@"    [12:00:00]"]);

	NSCalendar *calendar = [NSCalendar currentCalendar];

	NSDate *day = [calendar startOfDayForDate:[NSDate dateWithTimeIntervalSinceNow:(-2 * 24 * 60 * 60)]];

	NSDateFormatter *formatter = [NSDateFormatter new];

	formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
	formatter.dateFormat = @"yyyy-MM-dd";

	NSString *fileName = [[formatter stringFromDate:day] stringByAppendingString:@".txt"];

	NSURL *folderURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSUUID UUID].UUIDString];

	NSURL *queryURL = [folderURL URLByAppendingPathComponent:@"Libera (abcde)/Queries/Console" isDirectory:YES];

	XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtURL:queryURL withIntermediateDirectories:YES attributes:nil error:NULL]);

	NSString *contents = @"[10:00:00] <Console> first\n    second\n[10:00:30] joined\n    not part of anything\n";

	XCTAssertTrue([contents writeToURL:[queryURL URLByAppendingPathComponent:fileName] atomically:YES encoding:NSUTF8StringEncoding error:NULL]);

	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:@"view-1"
										 viewName:@"Console"
										 viewType:TLOMessageArchiveViewTypeQuery
										 serverId:@"server-1"
									   serverName:@"Libera.Chat"];

	__block NSString *resolvedFolder = nil;

	XCTestExpectation *expectation = [self expectationWithDescription:@"import"];

	[self.archive importTextLogsInFolder:folderURL resolver:^TLOMessageArchiveTextLogTarget *(NSString *serverFolder, TLOMessageArchiveViewType viewType, NSString *viewName) {
		resolvedFolder = [NSString stringWithFormat:@"%@/%lu/%@", serverFolder, viewType, viewName];

		return [[TLOMessageArchiveTextLogTarget alloc] initWithView:view];
	} progressHandler:nil completionHandler:^(NSUInteger count) {
		[expectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:10 handler:nil];

	NSString *expectedFolder = [NSString stringWithFormat:@"Libera (abcde)/%lu/Console", (unsigned long)TLOMessageArchiveViewTypeQuery];

	XCTAssertEqualObjects(resolvedFolder, expectedFolder);

	NSArray *bodies = @[@"first\nsecond"];

	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT body FROM messages"], bodies);

	[[NSFileManager defaultManager] removeItemAtURL:folderURL error:NULL];
}

- (void)testParsesQueries
{
	NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];

	calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];

	NSDate *now = [NSDate dateWithTimeIntervalSince1970:1791979200]; // 2026-10-14 12:00 UTC

	NSDate * (^day)(NSInteger, NSInteger, NSInteger) = ^NSDate *(NSInteger year, NSInteger month, NSInteger dayOfMonth) {
		NSDateComponents *components = [NSDateComponents new];

		components.year = year;
		components.month = month;
		components.day = dayOfMonth;

		return [calendar dateFromComponents:components];
	};

	TLOMessageArchiveQuery *query =
	[TLOMessageArchiveQuery queryWithString:@"from:@alice FROM:bob in:textual \"hello world\" deploy* has:link mentions:me http://example.org from: before:2026-10-05 after:2026-09 during:2026"
								   calendar:calendar
										now:now];

	NSArray *terms = @[@"hello world", @"deploy", @"http://example.org"];
	NSArray *nicknames = @[@"alice", @"bob"];
	NSArray *viewNames = @[@"textual"];

	XCTAssertEqualObjects(query.terms, terms);
	XCTAssertEqualObjects(query.nicknames, nicknames);
	XCTAssertEqualObjects(query.viewNames, viewNames);
	XCTAssertTrue(query.hasLink);
	XCTAssertTrue(query.mentionsMe);

	/* after: the day after September; before: the start of the day; during: narrowed by both */
	XCTAssertEqualObjects(query.earliestDate, day(2026, 10, 1));
	XCTAssertEqualObjects(query.latestDate, day(2026, 10, 5));

	/* Unknown or malformed filters and quoted ones are text; typographic quotes are quotes */
	query = [TLOMessageArchiveQuery queryWithString:@"has:files before:2026-02-30 \"from:alice\" “smart quotes” during:yesterday" calendar:calendar now:now];

	terms = @[@"has:files", @"before:2026-02-30", @"from:alice", @"smart quotes"];

	XCTAssertEqualObjects(query.terms, terms);
	XCTAssertEqual(query.nicknames.count, 0);
	XCTAssertEqualObjects(query.earliestDate, day(2026, 10, 13));
	XCTAssertEqualObjects(query.latestDate, day(2026, 10, 14));

	/* Filters still being typed: nothing to search for */
	XCTAssertTrue([TLOMessageArchiveQuery queryWithString:@" from: in: " calendar:calendar now:now].empty);
}

/* Words anywhere in a message, any case; filters; where; newest first; pages */
- (void)testSearchFindsAndFilters
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1791633600]; // 2026-10-10 12:00 UTC

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"the deploy went fine" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:1]]
		   inView:@"view-1" named:@"#textual" type:TLOMessageArchiveViewTypeChannel server:@"server-1" highlighted:NO hasLink:NO];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"deploying again, see https://example.org" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:2]]
		   inView:@"view-1" named:@"#textual" type:TLOMessageArchiveViewTypeChannel server:@"server-1" highlighted:NO hasLink:YES];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"Deploy notes" nickname:@"bob" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:3]]
		   inView:@"view-2" named:@"#other" type:TLOMessageArchiveViewTypeChannel server:@"server-1" highlighted:YES hasLink:NO];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"nothing to see" nickname:@"carol" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:4]]
		   inView:@"view-3" named:@"carol" type:TLOMessageArchiveViewTypeQuery server:@"server-2" highlighted:NO hasLink:NO];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"ok" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:5]]
		   inView:@"view-1" named:@"#textual" type:TLOMessageArchiveViewTypeChannel server:@"server-1" highlighted:NO hasLink:NO];
	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:@"deploy of last year" nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[NSDate dateWithTimeIntervalSince1970:1748779200]] // 2025-06-01
		   inView:@"view-1" named:@"#textual" type:TLOMessageArchiveViewTypeChannel server:@"server-1" highlighted:NO hasLink:NO];

	[self.archive flush];

	NSArray *expected = @[@"Deploy notes", @"deploying again, see https://example.org", @"the deploy went fine", @"deploy of last year"];

	XCTAssertEqualObjects([self bodiesFound:@"DEPLOY"], expected);

	expected = @[@"deploying again, see https://example.org", @"the deploy went fine", @"deploy of last year"];

	XCTAssertEqualObjects([self bodiesFound:@"deploy" inView:@"view-1"], expected);

	expected = @[@"the deploy went fine", @"deploy of last year"];

	XCTAssertEqualObjects([self bodiesFound:@"deploy from:ALICE"], expected);
	XCTAssertEqualObjects([self bodiesFound:@"deploy in:other"], @[@"Deploy notes"]);
	XCTAssertEqualObjects([self bodiesFound:@"in:carol"], @[@"nothing to see"]);
	XCTAssertEqualObjects([self bodiesFound:@"has:link"], @[@"deploying again, see https://example.org"]);
	XCTAssertEqualObjects([self bodiesFound:@"mentions:me"], @[@"Deploy notes"]);
	XCTAssertEqualObjects([self bodiesFound:@"\"deploy went\""], @[@"the deploy went fine"]);
	XCTAssertEqualObjects([self bodiesFound:@"deploy before:2026-01-01"], @[@"deploy of last year"]);

	/* Shorter than the index's three characters: found in the text */
	XCTAssertEqualObjects([self bodiesFound:@"ok"], @[@"ok"]);

	/* Nothing to search for, nothing found */
	XCTAssertEqual([self bodiesFound:@"  "].count, 0);

	/* Pages */
	TLOMessageArchiveQuery *query = [TLOMessageArchiveQuery queryWithString:@"deploy"];

	TLOMessageArchiveSearchPage *page = [self search:query offset:0 limit:2];

	XCTAssertEqual(page.results.count, 2);
	XCTAssertTrue(page.hasMore);

	page = [self search:query offset:2 limit:2];

	XCTAssertEqual(page.results.count, 2);
	XCTAssertFalse(page.hasMore);

	/* Best match finds the same */
	query.order = TLOMessageArchiveSearchOrderBestMatch;

	XCTAssertEqual([self search:query offset:0 limit:10].results.count, 4);

	/* What was found where, and how many */
	TLOMessageArchiveResult *result = [self search:[TLOMessageArchiveQuery queryWithString:@"in:other notes deploy"] offset:0 limit:1].results.firstObject;

	XCTAssertEqualObjects(result.viewName, @"#other");
	XCTAssertEqualObjects(result.nickname, @"bob");
	XCTAssertTrue(result.isHighlight);

	NSArray *ranges = @[[NSValue valueWithRange:NSMakeRange(0, 6)], [NSValue valueWithRange:NSMakeRange(7, 5)]];

	XCTAssertEqualObjects(result.matchRanges, ranges);

	XCTestExpectation *expectation = [self expectationWithDescription:@"count"];

	[self.archive countResultsOfSearch:query completionHandler:^(NSUInteger count) {
		XCTAssertEqual(count, 4);

		[expectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:10 handler:nil];
}

/* Each closed query was a view of its own: a reopened one takes in what was
 said with that nickname on that server, and nothing of anyone else's */
- (void)testReopenedQueryTakesInEarlierConversations
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1791633600];

	void (^say)(NSString *, NSString *, NSString *, NSString *, TLOMessageArchiveViewType) = ^(NSString *body, NSString *viewId, NSString *viewName, NSString *serverId, TLOMessageArchiveViewType type) {
		[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:body nickname:@"carol" msgid:nil command:@"PRIVMSG" time:time]
			   inView:viewId named:viewName type:type server:serverId highlighted:NO hasLink:NO];
	};

	say(@"first conversation", @"old-1", @"Carol", @"server-1", TLOMessageArchiveViewTypeQuery);
	say(@"second conversation", @"old-2", @"carol", @"server-1", TLOMessageArchiveViewTypeQuery);
	say(@"another network's carol", @"other-server", @"carol", @"server-2", TLOMessageArchiveViewTypeQuery);
	say(@"a channel named alike", @"a-channel", @"carol", @"server-1", TLOMessageArchiveViewTypeChannel);

	TLOMessageArchiveView *view =
	[[TLOMessageArchiveView alloc] initWithViewId:@"reopened"
										 viewName:@"carol"
										 viewType:TLOMessageArchiveViewTypeQuery
										 serverId:@"server-1"
									   serverName:@"server-1"];

	XCTestExpectation *expectation = [self expectationWithDescription:@"adopted"];

	[self.archive adoptEarlierConversationsOfView:view completionHandler:^{
		[expectation fulfill];
	}];

	[self waitForExpectationsWithTimeout:10 handler:nil];

	NSArray *expected = @[@"first conversation", @"second conversation"];

	XCTAssertEqualObjects([self bodiesForQuery:@"SELECT body FROM messages WHERE view_key = (SELECT id FROM views WHERE view_id = 'reopened') ORDER BY body"], expected);
	XCTAssertEqual([self bodiesForQuery:@"SELECT view_id FROM views WHERE view_id IN ('old-1', 'old-2')"].count, 0);
	XCTAssertEqual([self bodiesForQuery:@"SELECT view_id FROM views WHERE view_id IN ('other-server', 'a-channel')"].count, 2);

	/* Still found by the text index */
	XCTAssertEqual([self bodiesFound:@"conversation" inView:@"reopened"].count, 2);
}

/* A long message cut around what was found */
- (void)testSnippets
{
	NSMutableString *body = [NSMutableString string];

	for (NSUInteger i = 0; i < 30; i++) {
		[body appendString:@"lorem "];
	}

	[body appendString:@"the Needle is here"];

	for (NSUInteger i = 0; i < 30; i++) {
		[body appendString:@" ipsum"];
	}

	[self archive:[self lineOfType:TVCLogLineTypePrivateMessage body:body nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[NSDate date]]];

	[self.archive flush];

	TLOMessageArchiveResult *result = [self search:[TLOMessageArchiveQuery queryWithString:@"needle"] offset:0 limit:1].results.firstObject;

	NSArray<NSValue *> *ranges = nil;

	NSString *snippet = [result snippetWithMaximumLength:40 matchRanges:&ranges];

	XCTAssertTrue([snippet hasPrefix:@"…"]);
	XCTAssertTrue([snippet hasSuffix:@"…"]);
	XCTAssertLessThanOrEqual(snippet.length, 42);
	XCTAssertEqual(ranges.count, 1);
	XCTAssertEqualObjects([snippet substringWithRange:ranges.firstObject.rangeValue], @"Needle");

	/* Short enough: all of it */
	XCTAssertEqualObjects([result snippetWithMaximumLength:1000 matchRanges:NULL], body);
}

/* The chat's history past the scrollback: the archive's messages before
 the scrollback's first line, also those of the same time (a burst) */
- (void)testMessagesBeforeTheScrollback
{
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:1791633600];

	NSArray *bodies = @[@"a", @"b", @"c", @"d", @"e"];
	NSArray *offsets = @[@0, @60, @60, @60, @120];

	NSMutableArray<TVCLogLine *> *logLines = [NSMutableArray array];

	for (NSUInteger i = 0; i < bodies.count; i++) {
		TVCLogLine *logLine = [self lineOfType:TVCLogLineTypePrivateMessage body:bodies[i] nickname:@"alice" msgid:nil command:@"PRIVMSG" time:[time dateByAddingTimeInterval:[offsets[i] doubleValue]]];

		[logLines addObject:logLine];

		[self archive:logLine];
	}

	[self.archive flush];

	/* The scrollback starts at "c", which has the time of "b" and "d" */
	NSString *scrollbackLineId = logLines[2].uniqueIdentifier;
	NSTimeInterval scrollbackTime = logLines[2].receivedAt.timeIntervalSince1970;

	NSArray * (^messages)(int64_t, NSUInteger, NSUInteger, NSString *, NSUInteger *) = ^NSArray *(int64_t rowId, NSUInteger before, NSUInteger after, NSString *lineId, NSUInteger *anchorIndex) {
		XCTestExpectation *expectation = [self expectationWithDescription:@"messages"];

		__block NSArray *result = nil;

		[self.archive messagesInView:@"view-1" rowId:rowId before:before after:after scrollbackLineId:lineId scrollbackTime:scrollbackTime completionHandler:^(NSArray<TLOMessageArchiveResult *> *found, NSUInteger index) {
			result = found;

			*anchorIndex = index;

			[expectation fulfill];
		}];

		[self waitForExpectationsWithTimeout:10 handler:nil];

		return result;
	};

	NSUInteger anchorIndex = 0;

	NSArray *expected = @[@"a", @"b"];

	XCTAssertEqualObjects([messages(0, 10, 0, scrollbackLineId, &anchorIndex) valueForKey:@"body"], expected);
	XCTAssertEqual(anchorIndex, NSNotFound);

	/* Without its line in the archive (a join or the like): by time, with the
	 messages of that time, which came before it unless the scrollback has
	 them (the chat leaves those out by line id) */
	expected = @[@"a", @"b", @"c", @"d"];

	XCTAssertEqualObjects([messages(0, 10, 0, @"unknown", &anchorIndex) valueForKey:@"body"], expected);

	/* Around a message: up to the scrollback */
	NSArray<TLOMessageArchiveResult *> *older = messages(0, 10, 0, scrollbackLineId, &anchorIndex);

	expected = @[@"a", @"b"];

	XCTAssertEqualObjects([messages(older.firstObject.rowId, 5, 5, scrollbackLineId, &anchorIndex) valueForKey:@"body"], expected);
	XCTAssertEqual(anchorIndex, 0);

	/* One the scrollback has: none */
	TLOMessageArchiveResult *first = older.firstObject;

	NSArray *found = messages((first.rowId + 3), 5, 5, scrollbackLineId, &anchorIndex);

	XCTAssertEqual(found.count, 0);
	XCTAssertEqual(anchorIndex, NSNotFound);
}

@end


NS_ASSUME_NONNULL_END
