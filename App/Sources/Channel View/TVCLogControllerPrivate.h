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

#import "TVCLogController.h"

NS_ASSUME_NONNULL_BEGIN

@class ICLPayload, TPCThemeSettings;

@interface TVCLogController ()

/* The window showing it: changes when it pops out into its own */
- (void)setAttachedWindow:(TVCMainWindow *)attachedWindow;

/* The page has loaded and its saved history is shown: a jump made before
 that can fail (search) */
@property (readonly) BOOL historyIsShown;

/* Typing notifications: "… is typing" as the last line of the view */
- (void)setTypingIndicatorText:(NSString *)text;

/* The topic bar of a private message: the channels you share (IRC formatting) */
+ (BOOL)channelShowsQueryInfoBar:(nullable IRCChannel *)channel;
- (void)setQueryInfoBar:(NSString *)text;
- (void)removeTypingIndicator;

/* Replies: which actions the view offers on messages, after the
 connection or its capabilities change */
- (void)updateMessageActions;

/* Reactions: someone added or took back a reaction on a message;
 shown under it and saved with it */
- (void)setReaction:(NSString *)reaction byNickname:(NSString *)nickname onMessage:(NSString *)msgid added:(BOOL)added;

/* Known by the messages kept here (the last 2000) */
- (BOOL)messageIsFromLocalUser:(NSString *)msgid;
- (nullable NSString *)excerptOfMessage:(NSString *)msgid;
- (nullable NSDate *)receivedAtOfMessage:(NSString *)msgid;

/* Deleting: the message becomes "Message deleted" (by whom, why),
 in the view and in what is saved */
- (void)deleteMessage:(NSString *)msgid byNickname:(NSString *)nickname reason:(nullable NSString *)reason;

/* Keyboard focus on messages: while on, the window sends keys to the view */
@property (nonatomic, assign) BOOL messageFocusActive;

- (void)performMessageMenuCommand:(NSMenuItem *)sender; // Reply, React…, Delete… in the context menu

/* Failed sends: our message the server refused */
- (void)markLine:(NSString *)lineNumber asSendFailed:(NSString *)reason canResend:(BOOL)canResend; // NO: only the dots of a password are left
- (void)removeLineWithNumber:(NSString *)lineNumber;
- (void)performFailedSendAction:(NSString *)action onLine:(NSString *)lineNumber; // "resend" or "delete"

- (instancetype)initWithClient:(IRCClient *)client inWindow:(TVCMainWindow *)window NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithChannel:(IRCChannel *)channel inWindow:(TVCMainWindow *)window NS_DESIGNATED_INITIALIZER;

- (void)notifyDidBecomeHidden;
- (void)notifyDidBecomeVisible;
- (void)notifySelectionChanged;

- (void)changeScrollbackLimit;


- (void)reloadTheme;

- (void)print:(TVCLogLine *)logLine;
- (void)print:(TVCLogLine *)logLine completionBlock:(nullable TVCLogControllerPrintOperationCompletionBlock)completionBlock;

- (void)renderLogLineAtLineNumber:(NSString *)lineNumber
			  numberOfLinesBefore:(NSUInteger)numberOfLinesBefore
			   numberOfLinesAfter:(NSUInteger)numberOfLinesAfter
				  completionBlock:(void (^)(NSArray<NSDictionary<NSString *,id> *> * _Nonnull))completionBlock;

/* lineTime: when the line was received (0 when not known), to find where it
 was once the scrollback no longer has it */
- (void)renderLogLinesBeforeLineNumber:(NSString *)lineNumber
							  lineTime:(NSTimeInterval)lineTime
				  maximumNumberOfLines:(NSUInteger)maximumNumberOfLines
					   completionBlock:(void (^)(NSArray<NSDictionary<NSString *, id> *> *))completionBlock;

- (void)renderLogLinesAfterLineNumber:(NSString *)lineNumber
							 lineTime:(NSTimeInterval)lineTime
				 maximumNumberOfLines:(NSUInteger)maximumNumberOfLines
					  completionBlock:(void (^)(NSArray<NSDictionary<NSString *, id> *> *))completionBlock;

- (void)notifyLinesAddedToView:(NSArray<NSString *> *)lineNumbers;
- (void)notifyLinesRemovedFromView:(NSArray<NSString *> *)lineNumbers;

- (void)notifyJumpToLine:(NSString *)lineNumber successful:(BOOL)successful scrolledToBottom:(BOOL)scrolledToBottom;

- (void)notifyHistoricLogWillDeleteLines:(NSArray<NSString *> *)lineNumbers;

/* addressHasScheme: the message had the address with its scheme ("https://…"),
 not a bare "example.com" (no web page card for those) */
- (void)processInlineMediaAtAddress:(NSString *)address withUniqueIdentifier:(NSString *)uniqueIdentifier atLineNumber:(NSString *)lineNumber index:(NSUInteger)index addressHasScheme:(BOOL)addressHasScheme;

/* A shift-click on a link: as above, unless the address book says not to
 preview the sender's links */
- (void)processRequestedInlineMediaAtAddress:(NSString *)address withUniqueIdentifier:(NSString *)uniqueIdentifier atLineNumber:(NSString *)lineNumber index:(NSUInteger)index;

- (void)processingInlineMediaPayloadSucceeded:(ICLPayload *)payload;
- (void)processingInlineMediaPayload:(ICLPayload *)payload failedWithError:(NSError *)error;

- (void)logViewWebViewClosedUnexpectedly;
- (void)logViewWebViewFailedLoading;
- (void)logViewWebViewFinishedLoading;
- (void)logViewWebViewKeyDown:(NSEvent *)e;
- (void)logViewWebViewReceivedDropWithFiles:(NSArray<NSString *> *)files;

- (nullable TVCLogLine *)lastLine;

/* The font and layout rules of a page in a style's settings (not only the active style's) */
+ (NSMutableDictionary<NSString *, id> *)overrideStyleTokensForSettings:(TPCThemeSettings *)settings groupedDisplay:(BOOL)groupedDisplayEnabled;
@end

NS_ASSUME_NONNULL_END
