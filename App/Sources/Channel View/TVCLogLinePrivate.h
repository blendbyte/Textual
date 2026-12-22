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

#import "TVCLogLine.h"

NS_ASSUME_NONNULL_BEGIN

/* The command of the "Disconnected…" line printed in each channel, which
 Settings can dim or hide (the server console's copy has the default) */
TEXTUAL_EXTERN NSString * const TVCLogLineDisconnectCommandValue;

@interface TVCLogLine ()
/* How each of highlightKeywords matches, in the same order: a
 TXNicknameHighlightMatchType or IRCHighlightKeywordMatchTypeEveryMessage.
 nil on lines printed before: they match with Settings' method. */
@property (readonly, copy, nullable) NSArray<NSNumber *> *highlightKeywordMatchTypes;


- (NSString *)renderedBodyForTranscriptLog;
- (NSString *)renderedBodyForTranscriptLogInChannel:(nullable IRCChannel *)channel;

/* A line made from the message archive: with this identifier and
 from no session of the scrollback (shown as history) */
- (TVCLogLine *)copyAsArchivedLineWithUniqueIdentifier:(NSString *)uniqueIdentifier;

/* nil if the data is not an archived log line */
+ (nullable TVCLogLine *)logLineWithData:(NSData *)data uniqueIdentifier:(nullable NSString *)uniqueIdentifier;
- (nullable NSData *)archivedData;
@end

@interface TVCLogLineMutable ()
@property (nonatomic, copy, readwrite, nullable) NSArray<NSNumber *> *highlightKeywordMatchTypes;
@end

NS_ASSUME_NONNULL_END
