/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2010 - 2020 Codeux Software, LLC & respective contributors.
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

#import "IRCChannel.h"
#import "IRCChannelMemberListPrivate.h"
#import "TVCLogController.h"

NS_ASSUME_NONNULL_BEGIN

@class TVCLogLine, IRCChannelHighlightKeywords;

/* A new member list (memberInfo) after joining; object: the channel */
TEXTUAL_EXTERN NSNotificationName const IRCChannelMemberListWasCreatedNotification;

@interface IRCChannel () <IRCChannelMemberListPrivatePrototype>
@property (atomic, strong, nullable) IRCChannelHighlightKeywords *highlightKeywords; // built by IRCClient (Logging)

/* draft/chathistory, for this run of the app only (IRCClient+ChatHistory) */
@property (nonatomic, copy, nullable) NSString *chatHistoryAnchorMessageId; // newest message seen
@property (nonatomic, copy, nullable) NSDate *chatHistoryRequestTime; // when history was last asked for: later events were seen live
@property (nonatomic, copy, nullable) NSDate *chatHistoryAnchorTime;
@property (nonatomic, copy, nullable) NSDate *chatHistoryRequestBound; // the time asked from, when asked by time: lines up to it are on screen
@property (nonatomic, assign) NSUInteger chatHistoryRequestLimit; // lines asked for by the request under way
@property (nonatomic, assign) BOOL chatHistoryResumesFromLastSession; // in the list when this connection began: no anchor means asking from the server's last seen time
@property (nonatomic, strong, nullable) NSMutableOrderedSet<NSString *> *chatHistoryRecentMessageIds;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> *pendingReply; // +reply: msgid, nickname, excerpt (strings) and receivedAt (a date, when known) of the message being answered

/* draft/read-marker (IRCClient+ReadMarker) */
@property (nonatomic, copy, nullable) NSDate *readMarkerTime; // read up to here, by any client
@property (nonatomic, copy, nullable) NSDate *newestMessageTime; // newest message printed here

/* What the unread and highlight counts are made of, so a read marker from
 another client can take away the messages it covers */
@property (nonatomic, strong, nullable) NSMutableArray<NSDictionary *> *countedUnreadMessages;

- (void)countUnreadMessageAt:(nullable NSDate *)receivedAt highlight:(BOOL)highlight dock:(BOOL)dock;
- (BOOL)uncountUnreadMessagesUpTo:(NSDate *)readMarkerTime; // YES when a count changed
@property (nonatomic, assign, readwrite) IRCChannelStatus status;
@property (nonatomic, assign) BOOL sentInitialWhoRequest;
@property (nonatomic, assign) BOOL receivedWhoxAccountData; // WHOX answered: a nil account now means logged out, not unknown
@property (nonatomic, assign) BOOL whoxRefreshPending; // redraw the member list at the end of this WHOX answer

/* Typing notifications (+typing): who is typing here, until when */
@property (nonatomic, strong, nullable) NSMutableDictionary<NSString *, NSDate *> *typingNicknameExpiryDates;
@property (nonatomic, copy, nullable) NSDate *typingLastSentAt; // our last notification of any kind
@property (nonatomic, copy, nullable) NSDate *typingActiveSentAt; // our last "active", nil when we said nothing or "done"

/* YES when the set of typing nicknames changed */
- (BOOL)markNicknameAsTyping:(NSString *)nickname until:(NSDate *)expiryDate;
- (BOOL)clearTypingForNickname:(NSString *)nickname;

/* Sorted; drops those expired at date */
- (NSArray<NSString *> *)typingNicknamesAtDate:(NSDate *)date;
@property (nonatomic, assign) BOOL openedByOthers; // a private message someone else started in this session
@property (nonatomic, assign) BOOL localUserWroteHere; // a private message: previews load once you wrote in it (or share a channel)
@property (nonatomic, assign) BOOL channelModesReceived;
@property (nonatomic, assign) BOOL channelNamesReceived;
@property (nonatomic, assign, readwrite) BOOL errorOnLastJoinAttempt;

/* A private message's topic bar lists the channels you share with them:
 every one shared since the view opened (not saved) */
@property (nonatomic, copy, nullable) NSArray<NSString *> *queryInfoBarChannelNames;

- (instancetype)initWithConfig:(IRCChannelConfig *)config NS_DESIGNATED_INITIALIZER;

- (void)updateConfig:(IRCChannelConfig *)config;
- (void)updateConfig:(IRCChannelConfig *)config fireChangedNotification:(BOOL)fireChangedNotification;
- (void)updateConfig:(IRCChannelConfig *)config fireChangedNotification:(BOOL)fireChangedNotification updateStoredChannelList:(BOOL)updateStoredChannelList;

- (NSDictionary<NSString *, id> *)configurationDictionary;

/* The channel's own choice, or the global preference */
@property (readonly) BOOL removesFormatting;
@property (readonly) BOOL collapsesEvents;
@property (readonly, copy) NSDictionary<NSString *, NSString *> *eventDisplayByLineType; // "show", "dim" or "hide"

- (void)writeToLogLineToLogFile:(TVCLogLine *)logLine;
- (void)logFileWriteSessionBegin;
- (void)logFileWriteSessionEnd;

- (void)print:(TVCLogLine *)logLine;
- (void)print:(TVCLogLine *)logLine completionBlock:(nullable TVCLogControllerPrintOperationCompletionBlock)completionBlock;

- (void)reopenLogFileIfNeeded;
- (void)closeLogFile;
@end

NS_ASSUME_NONNULL_END
