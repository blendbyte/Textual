/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2008 - 2010 Satoshi Nakagawa <psychs AT limechat DOT net>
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

#import "NSObjectHelperPrivate.h"
#import "NSStringHelper.h"
#import "TXGlobalModels.h"
#import "IRCClientPrivate.h"
#import "IRCChannel.h"
#import "TPCNicknameColorStyleGeneratorPrivate.h"
#import "TPCPreferencesLocal.h"
#import "TPCThemeController.h"
#import "TPCTheme.h"
#import "TLOFileLoggerPrivate.h"
#import "TLOLocalization.h"
#import "TVCLogLineInternal.h"

NS_ASSUME_NONNULL_BEGIN

NSString * const TVCLogLineUndefinedNicknameFormat = @"<%@%n>";
NSString * const TVCLogLineActionNicknameFormat	= @"%@ ";
NSString * const TVCLogLineNoticeNicknameFormat	= @"-%@-";

NSString * const TVCLogLineSpecialNoticeMessageFormat = @"[%@]: %@";

NSString * const TVCLogLineDefaultCommandValue = @"-100";

NSString * const TVCLogLineDisconnectCommandValue = @"disconnect";

@interface TVCLogLine ()
@property (readonly, copy) NSDictionary<NSString *, id> *dictionaryValue;
@end

@implementation TVCLogLine

DESIGNATED_INITIALIZER_EXCEPTION_BODY_BEGIN
- (instancetype)init
{
	if ((self = [super init])) {
		[self populateDefaultsPostflight];

		return self;
	}

	return nil;
}
DESIGNATED_INITIALIZER_EXCEPTION_BODY_END

DESIGNATED_INITIALIZER_EXCEPTION_BODY_BEGIN
- (nullable instancetype)initWithData:(NSData *)data
{
	NSParameterAssert(data != nil);

	/* The decoded line takes the place of self. Secure decoding: every
	 field names its classes (-populateWithDecoder:), older archives too */
	NSError *decodeError = nil;

	TVCLogLine *logLine = [NSKeyedUnarchiver unarchivedObjectOfClass:[TVCLogLine class] fromData:data error:&decodeError];

	if (logLine == nil) {
		LogToConsoleError("Failed to unarchive a log line: %{public}@", decodeError.localizedDescription);
	}

	return logLine;
}
DESIGNATED_INITIALIZER_EXCEPTION_BODY_END

+ (nullable TVCLogLine *)logLineWithData:(NSData *)data uniqueIdentifier:(nullable NSString *)uniqueIdentifier
{
	NSParameterAssert(data != nil);

	/* Lines from early versions of the historic log don't carry their unique
	 identifier in the archive; the database row has it */
	TVCLogLine *object = nil;

	/* Unarchiving damaged data raises */
	@try {
		object = [[TVCLogLine alloc] initWithData:data];
	} @catch (NSException *exception) {
		LogToConsoleError("Failed to unarchive a log line: %{public}@", exception.reason);

		return nil;
	}

	if (object == nil || [object isKindOfClass:[TVCLogLine class]] == NO) {
		return nil;
	}

	if (object->_uniqueIdentifier == nil) {
		object->_uniqueIdentifier = [uniqueIdentifier copy];
	}

	return [object copy];
}

- (BOOL)populateWithDecoder:(NSCoder *)aDecoder
{
	self->_receivedAt = [aDecoder decodeObjectOfClass:[NSDate class] forKey:@"receivedAt"];

	self->_excludeKeywords = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSString class], nil]
												   forKey:@"excludeKeywords"];

	self->_highlightKeywords = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSString class], nil]
													 forKey:@"highlightKeywords"];

	id highlightKeywordMatchTypes = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSNumber class], nil]
															forKey:@"highlightKeywordMatchTypes"];

	self->_highlightKeywordMatchTypes = ([highlightKeywordMatchTypes isKindOfClass:[NSArray class]] ? highlightKeywordMatchTypes : nil);

	id rendererAttributes = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSDictionary class], [NSString class], [NSNumber class], nil]
													 forKey:@"rendererAttributes"];

	self->_rendererAttributes = ([rendererAttributes isKindOfClass:[NSDictionary class]] ? rendererAttributes : nil);

	id eventNicknames = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSString class], nil]
												 forKey:@"eventNicknames"];

	self->_eventNicknames = ([eventNicknames isKindOfClass:[NSArray class]] ? eventNicknames : nil);

	id reactions = [aDecoder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSString class], nil]
											forKey:@"reactions"];

	self->_reactions = ([reactions isKindOfClass:[NSArray class]] ? reactions : nil);

	self->_isEncrypted = [aDecoder decodeBoolForKey:@"isEncrypted"];
	self->_senderIsBot = [aDecoder decodeBoolForKey:@"senderIsBot"];
	self->_isPrivateInChannel = [aDecoder decodeBoolForKey:@"isPrivateInChannel"];
	self->_isRedacted = [aDecoder decodeBoolForKey:@"isRedacted"];
	self->_isFirstForDay = [aDecoder decodeBoolForKey:@"isFirstForDay"];

	self->_command = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"command"];
	self->_messageBody = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"messageBody"];
	self->_nickname = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"nickname"];
	self->_msgid = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"msgid"];
	self->_replyToMsgid = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"replyToMsgid"];
	self->_nicknameModeSymbol = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"nicknameModeSymbol"];
	self->_sendFailedReason = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"sendFailedReason"];

	self->_lineType = [aDecoder decodeIntegerForKey:@"lineType"];
	self->_memberType = [aDecoder decodeIntegerForKey:@"memberType"];

	self->_uniqueIdentifier = [aDecoder decodeObjectOfClass:[NSString class] forKey:@"uniqueIdentifier"];

	self->_sessionIdentifier = [aDecoder decodeIntegerForKey:@"sessionIdentifier"];

	[self tagSavedDisconnect];

	[self computeNicknameColorStyle];

	return YES;
}

/* Disconnects saved before they had a command of their own have the default
 one: they are known by their text, in the language the app is in now */
- (void)tagSavedDisconnect
{
	if (self->_lineType != TVCLogLineTypeDebug || [self->_command isEqualToString:TVCLogLineDefaultCommandValue] == NO) {
		return;
	}

	static NSSet<NSString *> *disconnectMessages = nil;

	static dispatch_once_t onceToken;

	dispatch_once(&onceToken, ^{
		disconnectMessages = [NSSet setWithArray:@[
			TXTLS(@"IRC[9b4-10]"),
			TXTLS(@"IRC[drg-b7]"),
			TXTLS(@"IRC[zro-bg]"),
			TXTLS(@"IRC[wcl-po]"),
			TXTLS(@"IRC[isx-fi]")
		]];
	});

	if ([disconnectMessages containsObject:self->_messageBody]) {
		self->_command = TVCLogLineDisconnectCommandValue;
	}
}

- (void)populateDefaultsPostflight
{
	[self populateDefaultUniqueIdentifier];
	[self populateDefaultSessionIdentifier];

	SetVariableIfNil(self->_command, TVCLogLineDefaultCommandValue)
	SetVariableIfNil(self->_messageBody, @"")
	SetVariableIfNil(self->_receivedAt, [NSDate date])

	if (self->_lineType == TVCLogLineTypeActionNoHighlight) {
		self->_lineType = TVCLogLineTypeAction;

		self->_highlightKeywords = nil;
		self->_highlightKeywordMatchTypes = nil;
	} else if (self->_lineType == TVCLogLineTypePrivateMessageNoHighlight) {
		self->_lineType = TVCLogLineTypePrivateMessage;

		self->_highlightKeywords = nil;
		self->_highlightKeywordMatchTypes = nil;
	}
}

- (TVCLogLine *)copyAsArchivedLineWithUniqueIdentifier:(NSString *)uniqueIdentifier
{
	NSParameterAssert(uniqueIdentifier != nil);

	/* A new object even when this one is immutable (its copy may be itself) */
	TVCLogLine *object = [[self mutableCopy] copy];

	object->_uniqueIdentifier = [uniqueIdentifier copy];

	/* Sessions are numbered below a million */
	object->_sessionIdentifier = 1000000;

	return object;
}

- (void)populateDefaultUniqueIdentifier
{
	if (self->_uniqueIdentifier != nil) {
		return;
	}

	self->_uniqueIdentifier = [self.class newUniqueIdentifier];
}

- (void)populateDefaultSessionIdentifier
{
	if (self->_sessionIdentifier != 0) {
		return;
	}

	self->_sessionIdentifier = [self.class currentSessionIdentifier];
}

- (void)encodeWithCoder:(NSCoder *)aCoder
{
	[aCoder encodeObject:self.command forKey:@"command"];
	[aCoder encodeObject:self.messageBody forKey:@"messageBody"];

	[aCoder maybeEncodeObject:self.excludeKeywords forKey:@"excludeKeywords"];
	[aCoder maybeEncodeObject:self.highlightKeywords forKey:@"highlightKeywords"];
	[aCoder maybeEncodeObject:self.highlightKeywordMatchTypes forKey:@"highlightKeywordMatchTypes"];
	[aCoder maybeEncodeObject:self.rendererAttributes forKey:@"rendererAttributes"];
	[aCoder maybeEncodeObject:self.eventNicknames forKey:@"eventNicknames"];
	[aCoder maybeEncodeObject:self.reactions forKey:@"reactions"];

	if (self.senderIsBot) {
		[aCoder encodeBool:YES forKey:@"senderIsBot"];
	}

	if (self.isPrivateInChannel) {
		[aCoder encodeBool:YES forKey:@"isPrivateInChannel"];
	}

	if (self.isRedacted) {
		[aCoder encodeBool:YES forKey:@"isRedacted"];
	}

	[aCoder maybeEncodeObject:self.msgid forKey:@"msgid"];
	[aCoder maybeEncodeObject:self.replyToMsgid forKey:@"replyToMsgid"];
	[aCoder maybeEncodeObject:self.nicknameModeSymbol forKey:@"nicknameModeSymbol"];
	[aCoder maybeEncodeObject:self.sendFailedReason forKey:@"sendFailedReason"];

	[aCoder maybeEncodeObject:self.nickname forKey:@"nickname"];

	[aCoder encodeBool:self.isEncrypted forKey:@"isEncrypted"];
	[aCoder encodeBool:self.isFirstForDay forKey:@"isFirstForDay"];

	[aCoder encodeObject:self.receivedAt forKey:@"receivedAt"];

	[aCoder encodeInteger:self.lineType forKey:@"lineType"];
	[aCoder encodeInteger:self.memberType forKey:@"memberType"];

	[aCoder encodeObject:self.uniqueIdentifier forKey:@"uniqueIdentifier"];

	[aCoder encodeInteger:self.sessionIdentifier forKey:@"sessionIdentifier"];
}

+ (BOOL)supportsSecureCoding
{
	return YES;
}

- (nullable NSData *)archivedData
{
	NSError *encodeError = nil;

	NSData *data = [NSKeyedArchiver archivedDataWithRootObject:self requiringSecureCoding:YES error:&encodeError];

	if (data == nil) {
		LogToConsoleError("Failed to archive a log line: %{public}@", encodeError.localizedDescription);
	}

	return data;
}

+ (NSString *)newUniqueIdentifier
{
	NSString *printIdentifier = [NSString stringWithUUID]; // Example: 68753A44-4D6F-1226-9C60-0050E4C00067

	return [printIdentifier substringFromIndex:19]; // Example: 9C60-0050E4C00067
}

+ (NSUInteger)currentSessionIdentifier
{
	static NSUInteger sessionIdentifier = 0;

	static dispatch_once_t onceToken;

	dispatch_once(&onceToken, ^{
		sessionIdentifier = TXRandomNumber(999999);
	});

	return sessionIdentifier;
}

+ (nullable NSString *)stringForLineType:(TVCLogLineType)type
{
#define _dv(lineType, returnValue)			case (lineType): { return (returnValue); break; }

	switch (type) {
		_dv(TVCLogLineTypeAction, @"action")
		_dv(TVCLogLineTypeActionNoHighlight, @"action")
		_dv(TVCLogLineTypeCTCP, @"ctcp")
		_dv(TVCLogLineTypeCTCPQuery, @"ctcp")
		_dv(TVCLogLineTypeCTCPReply, @"ctcp")
		_dv(TVCLogLineTypeDCCFileTransfer, @"dcc-file-transfer")
		_dv(TVCLogLineTypeDebug, @"debug")
		_dv(TVCLogLineTypeInvite, @"invite")
		_dv(TVCLogLineTypeJoin, @"join")
		_dv(TVCLogLineTypeKick, @"kick")
		_dv(TVCLogLineTypeKill, @"kill")
		_dv(TVCLogLineTypeMode, @"mode")
		_dv(TVCLogLineTypeNick, @"nick")
		_dv(TVCLogLineTypeNotice, @"notice")
		_dv(TVCLogLineTypeOffTheRecordEncryptionStatus, @"off-the-record-encryption-status")
		_dv(TVCLogLineTypePart, @"part")
		_dv(TVCLogLineTypePrivateMessage, @"privmsg")
		_dv(TVCLogLineTypePrivateMessageNoHighlight, @"privmsg")
		_dv(TVCLogLineTypeQuit, @"quit")
		_dv(TVCLogLineTypeTopic, @"topic")
		_dv(TVCLogLineTypeWebsite, @"website")
		_dv(TVCLogLineTypeAway, @"away")
		_dv(TVCLogLineTypeBack, @"back")

		default:
		{
			return nil;
		}
	}

#undef _dv
}

+ (NSString *)stringForMemberType:(TVCLogLineMemberType)type
{
	if (type == TVCLogLineMemberTypeLocalUser) {
		return @"myself";
	} else {
		return @"normal";
	}
}

- (nullable NSString *)lineTypeString
{
	return [self.class stringForLineType:self.lineType];
}

- (NSString *)memberTypeString
{
	return [self.class stringForMemberType:self.memberType];
}

- (NSString *)formattedTimestamp
{
	return [self formattedTimestampWithFormat:nil];
}

- (NSString *)formattedTimestampWithFormat:(nullable NSString *)format
{
	if (format.length == 0) {
		format = themeSettings().themeTimestampFormat;
	}

	if (format.length == 0) {
		format = [TPCPreferences themeTimestampFormat];
	}

	if (format.length == 0) {
		format = [TPCPreferences themeTimestampFormatDefault];
	}

	NSString *time = TXFormattedTimestamp(self.receivedAt, format);

	return time;
}

- (nullable NSString *)formattedNicknameInChannel:(nullable IRCChannel *)channel
{
	return [self formattedNicknameInChannel:channel withFormat:nil];
}

- (nullable NSString *)formattedNicknameInChannel:(nullable IRCChannel *)channel withFormat:(nullable NSString *)format
{
	if (self.nickname == nil) {
		return nil;
	}

	if (format == nil) {
		if (self.lineType == TVCLogLineTypeAction) {
			return [NSString stringWithFormat:TVCLogLineActionNicknameFormat, self.nickname];
		} else if (self.lineType == TVCLogLineTypeNotice) {
			return [NSString stringWithFormat:TVCLogLineNoticeNicknameFormat, self.nickname];
		}
	}

	/* The sender's rank when the line was written: saved lines are shown at
	 launch before the channel is joined, when nobody has one yet */
	return [channel.associatedClient formatNickname:self.nickname inChannel:channel withFormat:format modeSymbol:self.nicknameModeSymbol];
}

- (NSString *)renderedBodyForTranscriptLog
{
	return [self renderedBodyForTranscriptLogInChannel:nil];
}

- (NSString *)renderedBodyForTranscriptLogInChannel:(nullable IRCChannel *)channel
{
	NSMutableString *s = [NSMutableString string];

	NSString *timeFormatted = [self formattedTimestampWithFormat:TLOFileLoggerISOStandardClockFormat];

	if (timeFormatted) {
		[s appendString:timeFormatted];
		[s appendString:@" "];
	}

	NSString *nicknameFormatted = nil;

	if (self.lineType == TVCLogLineTypeAction) {
		nicknameFormatted = [self formattedNicknameInChannel:channel withFormat:TLOFileLoggerActionNicknameFormat];
	} else if (self.lineType == TVCLogLineTypeNotice) {
		nicknameFormatted = [self formattedNicknameInChannel:channel withFormat:TLOFileLoggerNoticeNicknameFormat];
	} else {
		nicknameFormatted = [self formattedNicknameInChannel:channel withFormat:TLOFileLoggerUndefinedNicknameFormat];
	}

	if (nicknameFormatted) {
		[s appendString:nicknameFormatted];
		[s appendString:@" "];
	}

	/* Later lines of a message are indented, so none of them can pass for a
	 line of its own (Import Text Logs joins them again) */
	[s appendString:[[self.messageBody componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@"\n    "]];

	return s.stripIRCEffects;
}

- (void)computeNicknameColorStyle
{
	if (self.nickname != nil &&
		(self.lineType == TVCLogLineTypePrivateMessage ||
		 self.lineType == TVCLogLineTypePrivateMessageNoHighlight ||
		 self.lineType == TVCLogLineTypeAction ||
		 self.lineType == TVCLogLineTypeActionNoHighlight))
	{
		BOOL isOverride = NO;

		self->_nicknameColorStyle =
		[TPCNicknameColorStyleGenerator nicknameColorStyleForString:self.nickname isOverride:&isOverride];

		self->_nicknameColorStyleOverride = isOverride;
	} else {
		self->_nicknameColorStyle = nil;
	}
}

- (void)populateDuringCopy:(__kindof XRPortablePropertyObject *)newObject mutableCopy:(BOOL)mutableCopy
{
	TVCLogLine *object = (TVCLogLine *)newObject;

	object->_uniqueIdentifier = self->_uniqueIdentifier;

	object->_isEncrypted = self->_isEncrypted;
	object->_isFirstForDay = self->_isFirstForDay;

	object->_excludeKeywords = self->_excludeKeywords;
	object->_highlightKeywords = self->_highlightKeywords;
	object->_highlightKeywordMatchTypes = self->_highlightKeywordMatchTypes;

	object->_rendererAttributes = self->_rendererAttributes;

	object->_eventNicknames = self->_eventNicknames;

	object->_reactions = self->_reactions;

	object->_senderIsBot = self->_senderIsBot;
	object->_isPrivateInChannel = self->_isPrivateInChannel;
	object->_isRedacted = self->_isRedacted;

	object->_msgid = self->_msgid;
	object->_replyToMsgid = self->_replyToMsgid;
	object->_nicknameModeSymbol = self->_nicknameModeSymbol;
	object->_sendFailedReason = self->_sendFailedReason;

	object->_receivedAt = self->_receivedAt;

	object->_command = self->_command;
	object->_messageBody = self->_messageBody;
	object->_nickname = self->_nickname;
	object->_nicknameColorStyle = self->_nicknameColorStyle;

	object->_nicknameColorStyleOverride = self->_nicknameColorStyleOverride;

	object->_lineType = self->_lineType;
	object->_memberType = self->_memberType;

	object->_sessionIdentifier = self->_sessionIdentifier;
}

- (__kindof XRPortablePropertyObject *)mutableClass
{
	return [TVCLogLineMutable self];
}

@end

#pragma mark -

@implementation TVCLogLineMutable

@dynamic command;
@dynamic excludeKeywords;
@dynamic highlightKeywords;
@dynamic highlightKeywordMatchTypes;
@dynamic rendererAttributes;
@dynamic isEncrypted;
@dynamic isFirstForDay;
@dynamic lineType;
@dynamic memberType;
@dynamic messageBody;
@dynamic nickname;
@dynamic eventNicknames;
@dynamic senderIsBot;
@dynamic isPrivateInChannel;
@dynamic msgid;
@dynamic replyToMsgid;
@dynamic nicknameModeSymbol;
@dynamic reactions;
@dynamic isRedacted;
@dynamic sendFailedReason;
@dynamic receivedAt;

+ (BOOL)isMutable
{
	return YES;
}

- (__kindof XRPortablePropertyObject *)immutableClass
{
	return [TVCLogLine self];
}

- (void)setIsEncrypted:(BOOL)isEncrypted
{
	if (self->_isEncrypted != isEncrypted) {
		self->_isEncrypted = isEncrypted;
	}
}

- (void)setIsFirstForDay:(BOOL)isFirstForDay
{
	if (self->_isFirstForDay != isFirstForDay) {
		self->_isFirstForDay = isFirstForDay;
	}
}

- (void)setExcludeKeywords:(nullable NSArray<NSString *> *)excludeKeywords
{
	if (self->_excludeKeywords != excludeKeywords) {
		self->_excludeKeywords = [excludeKeywords copy];
	}
}

- (void)setHighlightKeywords:(nullable NSArray<NSString *> *)highlightKeywords
{
	if (self->_highlightKeywords != highlightKeywords) {
		self->_highlightKeywords = [highlightKeywords copy];
	}
}

- (void)setHighlightKeywordMatchTypes:(nullable NSArray<NSNumber *> *)highlightKeywordMatchTypes
{
	if (self->_highlightKeywordMatchTypes != highlightKeywordMatchTypes) {
		self->_highlightKeywordMatchTypes = [highlightKeywordMatchTypes copy];
	}
}

- (void)setRendererAttributes:(nullable NSDictionary<NSString *, id> *)rendererAttributes
{
	if (self->_rendererAttributes != rendererAttributes) {
		self->_rendererAttributes = [rendererAttributes copy];
	}
}

- (void)setReceivedAt:(NSDate *)receivedAt
{
	NSParameterAssert(receivedAt != nil);

	if (self->_receivedAt != receivedAt) {
		self->_receivedAt = [receivedAt copy];
	}
}

- (void)setCommand:(NSString *)command
{
	NSParameterAssert(command != nil);

	if (self->_command != command) {
		self->_command = [command copy];
	}
}

- (void)setMessageBody:(NSString *)messageBody
{
	NSParameterAssert(messageBody != nil);

	if (self->_messageBody != messageBody) {
		self->_messageBody = [messageBody copy];
	}
}

- (void)setNickname:(nullable NSString *)nickname
{
	if (self->_nickname != nickname) {
		self->_nickname = [nickname copy];

		[self computeNicknameColorStyle];
	}
}

- (void)setMsgid:(nullable NSString *)msgid
{
	if (self->_msgid != msgid) {
		self->_msgid = [msgid copy];
	}
}

- (void)setReplyToMsgid:(nullable NSString *)replyToMsgid
{
	if (self->_replyToMsgid != replyToMsgid) {
		self->_replyToMsgid = [replyToMsgid copy];
	}
}

- (void)setNicknameModeSymbol:(nullable NSString *)nicknameModeSymbol
{
	if (self->_nicknameModeSymbol != nicknameModeSymbol) {
		self->_nicknameModeSymbol = [nicknameModeSymbol copy];
	}
}

- (void)setReactions:(nullable NSArray<NSDictionary<NSString *, id> *> *)reactions
{
	if (self->_reactions != reactions) {
		self->_reactions = [reactions copy];
	}
}

- (void)setEventNicknames:(nullable NSArray<NSString *> *)eventNicknames
{
	if (self->_eventNicknames != eventNicknames) {
		self->_eventNicknames = [eventNicknames copy];
	}
}

- (void)setSendFailedReason:(nullable NSString *)sendFailedReason
{
	if (self->_sendFailedReason != sendFailedReason) {
		self->_sendFailedReason = [sendFailedReason copy];
	}
}

- (void)setIsRedacted:(BOOL)isRedacted
{
	if (self->_isRedacted != isRedacted) {
		self->_isRedacted = isRedacted;
	}
}

- (void)setSenderIsBot:(BOOL)senderIsBot
{
	if (self->_senderIsBot != senderIsBot) {
		self->_senderIsBot = senderIsBot;
	}
}

- (void)setIsPrivateInChannel:(BOOL)isPrivateInChannel
{
	if (self->_isPrivateInChannel != isPrivateInChannel) {
		self->_isPrivateInChannel = isPrivateInChannel;
	}
}

- (void)setMemberType:(TVCLogLineMemberType)memberType
{
	if (self->_memberType != memberType) {
		self->_memberType = memberType;
	}
}

- (void)setLineType:(TVCLogLineType)lineType
{
	if (self->_lineType != lineType) {
		self->_lineType = lineType;
	}
}

@end

NS_ASSUME_NONNULL_END
