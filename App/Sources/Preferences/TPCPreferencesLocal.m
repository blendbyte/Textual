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

#import "TLOLocalization.h"
#import "TXGlobalModels.h"
#import "IRCWorldPrivate.h"
#import "TPCNicknameColorStyleGeneratorPrivate.h"
#import "TPCApplicationInfoPrivate.h"
#import "TPCPathInfoPrivate.h"
#import "TPCPreferencesUserDefaultsLocal.h"
#import "TPCResourceManager.h"
#import "ICPCoreMediaPrivate.h"
#import "TPCThemeController.h"
#import "TPCTheme.h"
#import "TPCPreferencesLocalPrivate.h"
#import "IRCHighlightKeywordPrivate.h"

NS_ASSUME_NONNULL_BEGIN

NSString * const TPCPreferencesThemeNameDefaultsKey	= @"Theme -> Name";
NSString * const TPCPreferencesThemeDarkModeNameDefaultsKey = @"Theme -> Dark Mode Name";

NSString * const TPCPreferencesThemeFontNameDefaultsKey	= @"Theme -> Font Name";
NSString * const TPCPreferencesThemeFontSizeDefaultsKey	= @"Theme -> Font Size";

NSString * const TPCPreferencesThemeFontNameSystemFont = @"-apple-system";

NSString * const TPCPreferencesGeneralEventDisplayDefaultsKey = @"DisplayEventInLogView -> Join, Part, Quit Display";
NSString * const TPCPreferencesGeneralEventCheckboxDefaultsKey = @"DisplayEventInLogView -> Join, Part, Quit";

NSString * const TPCPreferencesShowInlineMediaDefaultsKey = @"DisplayEventInLogView -> Inline Media";

NSString * const TPCPreferencesInputMarkdownDefaultsKey = @"Input -> Markdown Formatting";

NSString * const TPCPreferencesMessageArchiveKeepPeriodDefaultsKey = @"Message Archive -> Keep Period";

NSArray<NSString *> *TPCPreferencesInputCompletionDefaultsKeys(void)
{
	return @[@"Input Completion -> Nicknames",
			 @"Input Completion -> Channels",
			 @"Input Completion -> Commands",
			 @"Input Completion -> Emoji"];
}

NSString * const TPCPreferencesThemeNameMissingLocallyDefaultsKey = @"Theme -> Name -> Did Not Exist During Last Sync";

NSString * const TPCPreferencesThemeFontNameMissingLocallyDefaultsKey = @"Theme -> Font Name -> Did Not Exist During Last Sync";

NSUInteger const TPCPreferencesDictionaryVersion = 602;

NSNotificationName const TPCPreferencesPreventSleepWhileConnectedChangedNotification = @"TPCPreferencesPreventSleepWhileConnectedChangedNotification";

@implementation TPCPreferences (TPCPreferencesLocal)

#pragma mark -
#pragma mark Default Identity

+ (NSString *)_defaultNicknamePrefix
{
	return [self defaultPreferences][@"DefaultIdentity -> Nickname"];
}

+ (void)_populateDefaultNickname
{
	/* Using "Guest" as the default nickname may create conflicts as nickname guesses are 
	 exhausted while appending underscores. To fix this, a random number is appended to 
	 the end of the default nickname. */
	NSString *nicknamePrefix = [self _defaultNicknamePrefix];

	NSString *nickname = [nicknamePrefix stringByAppendingFormat:@"%lu", TXRandomNumber(100)];

	[RZUserDefaults() registerDefaults:@{@"DefaultIdentity -> Nickname" : nickname}];
}

+ (BOOL)isAutomaticNickname:(NSString *)nickname
{
	NSParameterAssert(nickname != nil);

	/* The registered default has this launch's number by now */
	NSString *nicknamePrefix = [[self _defaultNicknamePrefix] stringByTrimmingCharactersInSet:[NSCharacterSet decimalDigitCharacterSet]];

	NSString *pattern = [NSString stringWithFormat:@"^%@[0-9]{1,2}$", [NSRegularExpression escapedPatternForString:nicknamePrefix]];

	return ([nickname rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound);
}

+ (NSString *)defaultNickname
{
	return [RZUserDefaults() objectForKey:@"DefaultIdentity -> Nickname"];
}

+ (nullable NSString *)defaultAwayNickname
{
	return [RZUserDefaults() objectForKey:@"DefaultIdentity -> AwayNickname"];
}

+ (NSString *)defaultUsername
{
	return [RZUserDefaults() objectForKey:@"DefaultIdentity -> Username"];
}

+ (NSString *)defaultRealName
{
	return [RZUserDefaults() objectForKey:@"DefaultIdentity -> Realname"];
}

#pragma mark -
#pragma mark General Preferences

+ (NSUInteger)autojoinMaximumChannelJoins
{
	/* Zero would join nothing, and autojoin would never finish */
	return MAX([RZUserDefaults() unsignedIntegerForKey:@"AutojoinMaximumChannelJoinCount"], 1);
}

+ (NSTimeInterval)autojoinDelayBetweenChannelJoins
{
	return [RZUserDefaults() doubleForKey:@"AutojoinDelayBetweenChannelJoins"];
}

+ (NSTimeInterval)autojoinDelayAfterIdentification
{
	return [RZUserDefaults() doubleForKey:@"AutojoinDelayAfterIdentification"];
}

+ (NSString *)defaultKickMessage
{
	return [RZUserDefaults() objectForKey:@"ChannelOperatorDefaultLocalization -> Kick Reason"];
}

+ (NSString *)IRCopDefaultKillMessage
{
	return [RZUserDefaults() objectForKey:@"IRCopDefaultLocalizaiton -> Kill Reason"];
}

+ (NSString *)IRCopDefaultGlineMessage
{
	return [RZUserDefaults() objectForKey:@"IRCopDefaultLocalizaiton -> G:Line Reason"];
}

+ (NSString *)IRCopDefaultShunMessage
{
	return [RZUserDefaults() objectForKey:@"IRCopDefaultLocalizaiton -> Shun Reason"];
}

+ (nullable NSString *)masqueradeCTCPVersion
{
	return [RZUserDefaults() stringForKey:@"ApplicationCTCPVersionMasquerade"];
}

+ (BOOL)channelNavigationIsServerSpecific
{
	/* TDCChannelSpotlightController is observing this key with it hard coded.
	 If changed here, change there as well. */

	return [RZUserDefaults() boolForKey:@"ChannelNavigationIsServerSpecific"];
}

+ (BOOL)setAwayOnScreenSleep
{
	return [RZUserDefaults() boolForKey:@"SetAwayOnScreenSleep"];
}

+ (NSString *)awayMessage
{
	NSString *message = [[RZUserDefaults() stringForKey:@"AwayMessage"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

	if (message.length == 0) {
		return TXTLS(@"IRC[xog-in]");
	}

	return message;
}

+ (NSUInteger)channelListMinimumPeople
{
	return [RZUserDefaults() unsignedIntegerForKey:@"Channel List -> Minimum People"];
}

+ (BOOL)comeBackWhenSendingMessage
{
	return [RZUserDefaults() boolForKey:@"ComeBackWhenSendingMessage"];
}

+ (NSUInteger)awayAfterInactivityMinutes
{
	return [RZUserDefaults() unsignedIntegerForKey:@"AwayAfterInactivityMinutes"];
}

+ (BOOL)disconnectOnSleep
{
	return [RZUserDefaults() boolForKey:@"AutomaticallyDisconnectForSleepMode"];
}

+ (BOOL)disableSidebarTranslucency
{
	return [RZUserDefaults() boolForKey:@"DisableSidebarTranslucency"];
}

/* No longer a setting: the buttons beside the input field are gone */
+ (BOOL)hideMainWindowSegmentedController
{
	return YES;
}

+ (TXInputFieldPlacement)inputFieldPlacement
{
	return [RZUserDefaults() unsignedIntegerForKey:@"InputFieldPlacement"];
}

/* No longer a setting: highlights are always kept (IRCClient.cachedHighlights) */
+ (BOOL)logHighlights
{
	return YES;
}

+ (BOOL)clearAllConnections
{
	return [RZUserDefaults() boolForKey:@"ApplyCommandToAllConnections -> clearall"];
}

+ (BOOL)enableEchoMessageCapability
{
	return YES;
}

+ (BOOL)displayServerMOTD
{
	return [RZUserDefaults() boolForKey:@"DisplayServerMessageOfTheDayOnConnect"];
}

+ (BOOL)copyOnSelect
{
	return [RZUserDefaults() boolForKey:@"CopyTextSelectionOnMouseUp"];
}

+ (BOOL)replyToCTCPRequests
{
	return [RZUserDefaults() boolForKey:@"ReplyUnignoredExternalCTCPRequests"];
}

+ (BOOL)autoAddScrollbackMark
{
	return [RZUserDefaults() boolForKey:@"AutomaticallyAddScrollbackMarker"];
}

+ (BOOL)removeAllFormatting
{
	return [RZUserDefaults() boolForKey:@"RemoveIRCTextFormatting"];
}

+ (BOOL)automaticallyDetectHighlightSpam
{
	return [RZUserDefaults() boolForKey:@"AutomaticallyDetectHighlightSpam"];
}

/* Mass highlights: this many people named in one message, or more */
+ (NSUInteger)massHighlightThreshold
{
	NSInteger threshold = [RZUserDefaults() integerForKey:@"Highlights -> Mass Highlight Threshold"];

	if (threshold < 2) {
		return 2;
	}

	return threshold;
}

+ (BOOL)disableNicknameColorHashing
{
	return [RZUserDefaults() boolForKey:@"DisableRemoteNicknameColorHashing"];
}

+ (BOOL)conversationTrackingIncludesUserModeSymbol
{
	return [RZUserDefaults() boolForKey:@"ConversationTrackingIncludesUserModeSymbol"];
}

+ (BOOL)rightToLeftFormatting
{
	return [RZUserDefaults() boolForKey:@"RightToLeftTextFormatting"];
}

+ (BOOL)displayDockBadge
{
	return [RZUserDefaults() boolForKey:@"DisplayDockBadges"];
}

+ (BOOL)amsgAllConnections
{
	return [RZUserDefaults() boolForKey:@"ApplyCommandToAllConnections -> amsg"];
}

+ (BOOL)awayAllConnections
{
	return [RZUserDefaults() boolForKey:@"ApplyCommandToAllConnections -> away"];
}

+ (BOOL)giveFocusOnMessageCommand
{
	return [RZUserDefaults() boolForKey:@"FocusSelectionOnMessageCommandExecution"];
}

+ (BOOL)memberListSortFavorsServerStaff
{
	return [RZUserDefaults() boolForKey:@"MemberListSortFavorsServerStaff"];
}

/* No longer settings: what they did by default always happens */
+ (BOOL)memberListUpdatesUserInfoPopoverOnScroll
{
	return YES;
}

+ (BOOL)memberListDisplayNoModeSymbol
{
	return YES;
}

+ (BOOL)postNotificationsWhileInFocus
{
	return [RZUserDefaults() boolForKey:@"PostNotificationsWhileInFocus"];
}

+ (BOOL)automaticallyFilterUnicodeTextSpam
{
	return [RZUserDefaults() boolForKey:@"AutomaticallyFilterUnicodeTextSpam"];
}

+ (BOOL)nickAllConnections
{
	return [RZUserDefaults() boolForKey:@"ApplyCommandToAllConnections -> nick"];
}

+ (BOOL)confirmQuit
{
	return [RZUserDefaults() boolForKey:@"ConfirmApplicationQuit"];
}

+ (BOOL)rememberServerListQueryStates
{
	return [RZUserDefaults() boolForKey:@"ServerListRetainsQueriesBetweenRestarts"];
}

+ (BOOL)rejoinOnKick
{
	return [RZUserDefaults() boolForKey:@"RejoinChannelOnLocalKick"];
}

+ (BOOL)reloadScrollbackOnLaunch
{
	return [RZUserDefaults() boolForKey:@"ReloadScrollbackOnLaunch"];
}

+ (BOOL)autoJoinOnInvite
{
	return [RZUserDefaults() boolForKey:@"AutojoinChannelOnInvite"];
}

/* Settings offers "Connects" and "Connects or disconnects": disconnecting
 alone (possible in Textual 7, and imported from it) connects too, as the
 choice it shows says */
+ (BOOL)connectOnDoubleclick
{
	return ([RZUserDefaults() boolForKey:@"ServerListDoubleClickConnectServer"] ||
			[RZUserDefaults() boolForKey:@"ServerListDoubleClickDisconnectServer"]);
}

+ (BOOL)disconnectOnDoubleclick
{
	return [RZUserDefaults() boolForKey:@"ServerListDoubleClickDisconnectServer"];
}

/* "Joins" or "Joins or leaves", as with servers */
+ (BOOL)joinOnDoubleclick
{
	return ([RZUserDefaults() boolForKey:@"ServerListDoubleClickJoinChannel"] ||
			[RZUserDefaults() boolForKey:@"ServerListDoubleClickLeaveChannel"]);
}

+ (BOOL)leaveOnDoubleclick
{
	return [RZUserDefaults() boolForKey:@"ServerListDoubleClickLeaveChannel"];
}

+ (BOOL)logToDisk
{
	return [RZUserDefaults() boolForKey:@"LogTranscript"];
}

+ (BOOL)logToDiskIsEnabled
{
	return ([RZUserDefaults() boolForKey:@"LogTranscript"] &&
			[TPCPathInfo transcriptFolderURL] != nil);
}

+ (BOOL)openBrowserInBackground
{
	return [RZUserDefaults() boolForKey:@"OpenClickedLinksInBackgroundBrowser"];
}

+ (BOOL)showDateChanges
{
	return [RZUserDefaults() boolForKey:@"DisplayEventInLogView -> Date Changes"];
}

+ (TVCLogLineGroupingStyle)messageGroupingStyle
{
	return (TVCLogLineGroupingStyle)[RZUserDefaults() unsignedIntegerForKey:@"DisplayEventInLogView -> Message Grouping Style"];
}

+ (void)setMessageGroupingStyle:(TVCLogLineGroupingStyle)messageGroupingStyle
{
	[RZUserDefaults() setUnsignedInteger:messageGroupingStyle forKey:@"DisplayEventInLogView -> Message Grouping Style"];
}

+ (TPCMessageSpacing)messageSpacing
{
	NSUInteger messageSpacing = [RZUserDefaults() unsignedIntegerForKey:@"Theme -> Message Spacing"];

	if (messageSpacing > TPCMessageSpacingRoomy) {
		return TPCMessageSpacingStandard;
	}

	return messageSpacing;
}

+ (BOOL)showInlineMedia
{
	return [RZUserDefaults() boolForKey:TPCPreferencesShowInlineMediaDefaultsKey];
}

+ (BOOL)highlightsNotifyWhenMuted
{
	return [RZUserDefaults() boolForKey:@"Notifications -> Highlights When Muted"];
}

/* Settings › Lists: Standard, Large, Larger */
+ (CGFloat)listTextScale
{
	switch ([RZUserDefaults() integerForKey:@"Lists -> Text Size"]) {
		case 1: return (14.0 / 12.0);
		case 2: return (16.0 / 12.0);
		default: return 1.0;
	}
}

+ (BOOL)repliesCountAsHighlights
{
	return [RZUserDefaults() boolForKey:@"Highlights -> Replies Count"];
}

+ (BOOL)inputMarkdownEnabled
{
	return [RZUserDefaults() boolForKey:TPCPreferencesInputMarkdownDefaultsKey];
}

+ (BOOL)inputCompletionEnabledForKind:(NSUInteger)kind
{
	NSArray *keys = TPCPreferencesInputCompletionDefaultsKeys();

	if (kind >= keys.count) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:keys[kind]];
}

+ (NSArray<NSString *> *)inlineMediaDisabledServices
{
	NSArray *services = [RZUserDefaults() arrayForKey:@"InlineMediaDisabledServices"];

	if (services == nil) {
		return @[];
	}

	return services;
}

+ (void)setInlineMediaDisabledServices:(NSArray<NSString *> *)inlineMediaDisabledServices
{
	[RZUserDefaults() setObject:inlineMediaDisabledServices forKey:@"InlineMediaDisabledServices"];
}

+ (BOOL)inlineMediaServiceIsEnabled:(NSString *)serviceName
{
	NSParameterAssert(serviceName != nil);

	return ([[self inlineMediaDisabledServices] containsObject:serviceName] == NO);
}

+ (void)setInlineMediaService:(NSString *)serviceName enabled:(BOOL)enabled
{
	NSParameterAssert(serviceName != nil);

	NSMutableOrderedSet<NSString *> *services = [NSMutableOrderedSet orderedSetWithArray:[self inlineMediaDisabledServices]];

	if (enabled) {
		[services removeObject:serviceName];
	} else {
		[services addObject:serviceName];
	}

	[self setInlineMediaDisabledServices:services.array];
}

+ (void)setInlineMediaWebPageCards:(BOOL)inlineMediaWebPageCards
{
	[RZUserDefaults() setBool:inlineMediaWebPageCards forKey:@"InlineMediaWebPageCards"];
}

+ (BOOL)inlineMediaAudio
{
	return [RZUserDefaults() boolForKey:@"InlineMediaAudio"];
}

+ (TXInlineMediaDomainRuleMode)inlineMediaDomainRuleMode
{
	return (TXInlineMediaDomainRuleMode)[RZUserDefaults() unsignedIntegerForKey:@"InlineMediaDomainRuleMode"];
}

+ (NSArray<NSString *> *)inlineMediaDomains
{
	NSArray *domains = [RZUserDefaults() arrayForKey:@"InlineMediaDomainList"];

	if (domains == nil) {
		return @[];
	}

	/* Anything but a string (an imported or hand-edited file) is left out */
	return [domains filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id domain, NSDictionary *bindings) {
		return [domain isKindOfClass:[NSString class]];
	}]];
}

+ (NSArray<NSString *> *)normalizedInlineMediaDomains:(NSArray *)domains
{
	NSParameterAssert(domains != nil);

	NSMutableArray<NSString *> *normalizedDomains = [NSMutableArray arrayWithCapacity:domains.count];

	for (id domain in domains) {
		if ([domain isKindOfClass:[NSString class]] == NO) {
			continue;
		}

		NSString *normalizedDomain = [self normalizedInlineMediaDomain:domain];

		if (normalizedDomain && [normalizedDomains containsObject:normalizedDomain] == NO) {
			[normalizedDomains addObject:normalizedDomain];
		}
	}

	return [normalizedDomains copy];
}

+ (void)setInlineMediaDomains:(NSArray<NSString *> *)inlineMediaDomains
{
	[RZUserDefaults() setObject:inlineMediaDomains forKey:@"InlineMediaDomainList"];
}

+ (nullable NSString *)normalizedInlineMediaDomain:(NSString *)domain
{
	NSParameterAssert(domain != nil);

	NSString *host = domain.trim.lowercaseString;

	/* An address pasted whole */
	if ([host containsString:@"://"]) {
		host = [NSURL URLWithString:host].host.lowercaseString;
	} else {
		NSRange pathStart = [host rangeOfString:@"/"];

		if (pathStart.location != NSNotFound) {
			host = [host substringToIndex:pathStart.location];
		}
	}

	if ([host hasPrefix:@"*."]) {
		host = [host substringFromIndex:2];
	}

	host = [host stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"."]];

	/* No port, no user, no spaces; at least one dot ("localhost" is never previewed anyway) */
	if (host.length == 0 ||
		[host containsString:@"."] == NO ||
		[host rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@":@ \t"]].location != NSNotFound)
	{
		return nil;
	}

	return host;
}

+ (void)migrateInlineMediaLimits
{
	NSArray<NSString *> *limitKeys = @[@"InlineMediaLimitToBasics",
									   @"InlineMediaLimitBasicsToFiles",
									   @"InlineMediaLimitInsecureContent",
									   @"InlineMediaLimitNaughtyContent",
									   @"InlineMediaLimitUnsafeContent",
									   @"InlineMediaCheckEverything"];

	/* "Load everything" previewed any link: web page cards, off by default
	 now, stay on for those who had it (decided 2026-11-18). Before the limit
	 below, which turns them off again. */
	id checkEverything = [RZUserDefaults() objectForKey:@"InlineMediaCheckEverything"];

	if ([checkEverything respondsToSelector:@selector(boolValue)] && [checkEverything boolValue]) {
		[self setInlineMediaWebPageCards:YES];
	}

	id limitToBasics = [RZUserDefaults() objectForKey:@"InlineMediaLimitToBasics"];

	/* Files and clip services (Giphy, Gyazo, …) stay; "Including video
	 services" folds into this; the other limits go without effect: "safe
	 to view in public" (Pornhub only), plain HTTP (never previewed), "safe
	 sources" (X cards show for everyone) */
	if ([limitToBasics respondsToSelector:@selector(boolValue)] && [limitToBasics boolValue]) {
		[self setInlineMediaWebPageCards:NO];

		NSMutableOrderedSet<NSString *> *services = [NSMutableOrderedSet orderedSetWithArray:[self inlineMediaDisabledServices]];

		[services addObjectsFromArray:[ICPCoreMedia cardServiceNames]];

		[self setInlineMediaDisabledServices:services.array];
	}

	for (NSString *limitKey in limitKeys) {
		[RZUserDefaults() removeObjectForKey:limitKey];
	}
}

/* Joins, parts and quits all hidden */
+ (BOOL)showJoinLeave
{
	return ([self eventDisplayForKind:TPCEventKindJoins] != TPCEventDisplayHide ||
			[self eventDisplayForKind:TPCEventKindParts] != TPCEventDisplayHide ||
			[self eventDisplayForKind:TPCEventKindQuits] != TPCEventDisplayHide);
}

+ (TXGeneralEventDisplay)generalEventDisplay
{
	if ([self showJoinLeave] == NO) {
		return TXGeneralEventDisplayHide;
	}

	return (([self collapseEvents]) ? TXGeneralEventDisplayCollapse : TXGeneralEventDisplayShow);
}

+ (NSString *)_defaultsKeyForEventKind:(TPCEventKind)kind
{
	static NSArray<NSString *> *keys = nil;

	static dispatch_once_t onceToken;

	dispatch_once(&onceToken, ^{
		keys = @[
			@"Event Display -> Joins",
			@"Event Display -> Parts",
			@"Event Display -> Quits",
			@"Event Display -> Nickname Changes",
			@"Event Display -> Away Changes",
			@"Event Display -> Kicks",
			@"Event Display -> Mode Changes",
			@"Event Display -> Topic Changes",
			@"Event Display -> Disconnects"
		];
	});

	NSParameterAssert(kind < keys.count);

	return keys[kind];
}

+ (TPCEventDisplay)eventDisplayForKind:(TPCEventKind)kind
{
	NSUInteger display = [RZUserDefaults() unsignedIntegerForKey:[self _defaultsKeyForEventKind:kind]];

	if (display > TPCEventDisplayHide) {
		return TPCEventDisplayShow;
	}

	return (TPCEventDisplay)display;
}

+ (void)setEventDisplay:(TPCEventDisplay)display forKind:(TPCEventKind)kind
{
	[RZUserDefaults() setUnsignedInteger:display forKey:[self _defaultsKeyForEventKind:kind]];
}

+ (BOOL)collapseEvents
{
	return [RZUserDefaults() boolForKey:@"Event Display -> Collapse"];
}

+ (void)setCollapseEvents:(BOOL)collapseEvents
{
	[RZUserDefaults() setBool:collapseEvents forKey:@"Event Display -> Collapse"];
}

+ (NSDictionary<NSString *, NSString *> *)eventDisplayByLineType
{
	NSArray *displayNames = @[@"show", @"dim", @"hide"];

	NSDictionary<NSString *, NSNumber *> *kindsByLineType = @{
		@"join" : @(TPCEventKindJoins),
		@"part" : @(TPCEventKindParts),
		@"quit" : @(TPCEventKindQuits),
		@"nick" : @(TPCEventKindNicknameChanges),
		@"away" : @(TPCEventKindAwayChanges),
		@"back" : @(TPCEventKindAwayChanges),
		@"kick" : @(TPCEventKindKicks),
		@"mode" : @(TPCEventKindModeChanges),
		@"topic" : @(TPCEventKindTopicChanges),
		@"disconnect" : @(TPCEventKindDisconnects) // debug lines of that command (eventGroups.js)
	};

	NSMutableDictionary<NSString *, NSString *> *displayByLineType = [NSMutableDictionary dictionary];

	[kindsByLineType enumerateKeysAndObjectsUsingBlock:^(NSString *lineType, NSNumber *kind, BOOL *stop) {
		displayByLineType[lineType] = displayNames[[self eventDisplayForKind:kind.unsignedIntegerValue]];
	}];

	return [displayByLineType copy];
}

/* The one setting covered joins, parts, quits, nickname changes, kicks and
 mode changes: Hide hid them all, Show and Collapse showed them */
+ (void)setGeneralEventDisplay:(TXGeneralEventDisplay)generalEventDisplay
{
	TPCEventDisplay display = ((generalEventDisplay == TXGeneralEventDisplayHide) ? TPCEventDisplayHide : TPCEventDisplayShow);

	for (NSNumber *kind in @[@(TPCEventKindJoins), @(TPCEventKindParts), @(TPCEventKindQuits),
							 @(TPCEventKindNicknameChanges), @(TPCEventKindKicks), @(TPCEventKindModeChanges)])
	{
		[self setEventDisplay:display forKind:kind.unsignedIntegerValue];
	}

	if (generalEventDisplay != TXGeneralEventDisplayHide) {
		[self setCollapseEvents:(generalEventDisplay == TXGeneralEventDisplayCollapse)];
	}
}

/* Textual 7's "Join, Part, Quit" checkbox and the Show / Collapse / Hide
 setting that followed it (also what a Textual 7 import writes) become
 the per-kind settings, once; their keys are gone afterwards */
+ (void)migrateGeneralEventPreference
{
	NSString *checkboxKey = TPCPreferencesGeneralEventCheckboxDefaultsKey;

	id checkboxValue = [RZUserDefaults() objectForKey:checkboxKey];

	if (checkboxValue) {
		[self setGeneralEventDisplay:[self generalEventDisplayForCheckboxValue:checkboxValue]];

		[RZUserDefaults() removeObjectForKey:checkboxKey];
	}

	NSString *displayKey = TPCPreferencesGeneralEventDisplayDefaultsKey;

	id displayValue = [RZUserDefaults() objectForKey:displayKey];

	if ([displayValue respondsToSelector:@selector(unsignedIntegerValue)]) {
		NSUInteger generalEventDisplay = [displayValue unsignedIntegerValue];

		if (generalEventDisplay <= TXGeneralEventDisplayHide) {
			[self setGeneralEventDisplay:(TXGeneralEventDisplay)generalEventDisplay];
		}
	}

	if (displayValue) {
		[RZUserDefaults() removeObjectForKey:displayKey];
	}
}

/* The member list's default width went from 120 (its minimum) to 190.
 The width is saved whether or not it was ever dragged, so a saved 120 is
 taken as "never resized" and moves to the new default, once */
+ (void)migrateMemberListWidth
{
#define _migratedKey		@"TPCPreferences -> Migration -> Member List Width (800)"
#define _framesKey			@"Window -> Main Window -> Split Channel View Saved Frames"

	if ([RZUserDefaults() boolForKey:_migratedKey]) {
		return;
	}

	[RZUserDefaults() setBool:YES forKey:_migratedKey];

	NSDictionary *frames = [RZUserDefaults() dictionaryForKey:_framesKey];

	if ([frames doubleForKey:@"memberList"] != 120) {
		return;
	}

	NSMutableDictionary *framesMutable = [frames mutableCopy];

	framesMutable[@"memberList"] = @(190);

	[RZUserDefaults() setObject:[framesMutable copy] forKey:_framesKey];

#undef _framesKey
#undef _migratedKey
}

+ (TXGeneralEventDisplay)generalEventDisplayForCheckboxValue:(nullable id)checkboxValue
{
	/* Textual 7 showed them unless the checkbox was turned off */
	if ([checkboxValue respondsToSelector:@selector(boolValue)] && [checkboxValue boolValue] == NO) {
		return TXGeneralEventDisplayHide;
	}

	return TXGeneralEventDisplayShow;
}

+ (BOOL)commandReturnSendsMessageAsAction
{
	return [RZUserDefaults() boolForKey:@"CommandReturnSendsMessageAsAction"];
}

+ (BOOL)controlEnterSendsMessage
{
	return [RZUserDefaults() boolForKey:@"ControlEnterSendsMessage"];
}

+ (BOOL)displayPublicMessageCountOnDockBadge
{
	return [RZUserDefaults() boolForKey:@"DisplayPublicMessageCountInDockBadge"];
}

+ (BOOL)highlightCurrentNickname
{
	return [RZUserDefaults() boolForKey:@"TrackNicknameHighlightsOfLocalUser"];
}

+ (BOOL)sendTypingNotifications
{
	return [RZUserDefaults() boolForKey:@"Typing Notifications -> Send"];
}

+ (void)setSendTypingNotifications:(BOOL)sendTypingNotifications
{
	[RZUserDefaults() setBool:sendTypingNotifications forKey:@"Typing Notifications -> Send"];
}

+ (BOOL)showAddressesInJoinsAndParts
{
	return [RZUserDefaults() boolForKey:@"Event Display -> Show Addresses"];
}

+ (BOOL)showTypingNotifications
{
	return [RZUserDefaults() boolForKey:@"Typing Notifications -> Show"];
}

+ (void)setShowTypingNotifications:(BOOL)showTypingNotifications
{
	[RZUserDefaults() setBool:showTypingNotifications forKey:@"Typing Notifications -> Show"];
}

+ (TPCMessageArchiveKeepPeriod)messageArchiveKeepPeriod
{
	return [RZUserDefaults() integerForKey:TPCPreferencesMessageArchiveKeepPeriodDefaultsKey];
}

+ (void)setMessageArchiveKeepPeriod:(TPCMessageArchiveKeepPeriod)messageArchiveKeepPeriod
{
	[RZUserDefaults() setInteger:messageArchiveKeepPeriod forKey:TPCPreferencesMessageArchiveKeepPeriodDefaultsKey];
}

+ (BOOL)keepChannelListSorted
{
	return [RZUserDefaults() boolForKey:@"Server List -> Keep Channels Sorted"];
}

+ (void)setKeepChannelListSorted:(BOOL)keepChannelListSorted
{
	[RZUserDefaults() setBool:keepChannelListSorted forKey:@"Server List -> Keep Channels Sorted"];
}

+ (BOOL)inputHistoryIsChannelSpecific
{
	return [RZUserDefaults() boolForKey:@"SaveInputHistoryPerSelection"];
}

+ (CGFloat)swipeMinimumLength
{
	return [RZUserDefaults() doubleForKey:@"SwipeMinimumLength"];
}

+ (NSUInteger)trackUserAwayStatusMaximumChannelSize
{
	return [RZUserDefaults() unsignedIntegerForKey:@"TrackUserAwayStatusMaximumChannelSize"];
}

+ (TXTabKeyAction)tabKeyAction
{
	return (TXTabKeyAction)[RZUserDefaults() unsignedIntegerForKey:@"Keyboard -> Tab Key Action"];
}

+ (TXNicknameHighlightMatchType)highlightMatchingMethod
{
	return (TXNicknameHighlightMatchType)[RZUserDefaults() unsignedIntegerForKey:@"NicknameHighlightMatchingType"];
}

/* Each word has its own match type: Settings' method is the nickname's and
 new words', which a regular expression can't be. It stays what it was so
 that words saved before, and lines printed before, keep their meaning. */
+ (TXNicknameHighlightMatchType)highlightNicknameMatchingMethod
{
	TXNicknameHighlightMatchType matchType = [self highlightMatchingMethod];

	if (matchType == TXNicknameHighlightMatchTypePartial) {
		return TXNicknameHighlightMatchTypePartial;
	}

	return TXNicknameHighlightMatchTypeExact;
}

+ (TXUserDoubleClickAction)userDoubleClickOption
{
	return (TXUserDoubleClickAction)[RZUserDefaults() unsignedIntegerForKey:@"UserListDoubleClickAction"];
}

+ (TXNoticeSendLocation)locationToSendNotices
{
	return (TXNoticeSendLocation)[RZUserDefaults() unsignedIntegerForKey:@"DestinationOfNonserverNotices"];
}

+ (void)setLocationToSendNotices:(TXNoticeSendLocation)locationToSendNotices
{
	[RZUserDefaults() setUnsignedInteger:locationToSendNotices forKey:@"DestinationOfNonserverNotices"];
}

+ (TXCommandWKeyAction)commandWKeyAction
{
	return (TXCommandWKeyAction)[RZUserDefaults() unsignedIntegerForKey:@"Keyboard -> Command+W Key Action"];
}

+ (TXHostmaskBanFormat)banFormat
{
	return (TXHostmaskBanFormat)[RZUserDefaults() unsignedIntegerForKey:@"DefaultBanCommandHostmaskFormat"];
}

+ (TVCMainWindowTextViewFontSize)mainTextViewFontSize
{
	NSUInteger fontSize = [RZUserDefaults() unsignedIntegerForKey:@"Main Input Text Field -> Font Size"];

	/* A value from an imported or hand-edited file has no font */
	if (fontSize < TVCMainWindowTextViewFontSizeNormal || fontSize > TVCMainWindowTextViewFontSizeHumongous) {
		return TVCMainWindowTextViewFontSizeNormal;
	}

	return (TVCMainWindowTextViewFontSize)fontSize;
}

+ (BOOL)focusMainTextViewOnSelectionChange
{
	return [RZUserDefaults() boolForKey:@"Main Input Text Field -> Focus When Changing Views"];
}

+ (BOOL)preferModernCiphers
{
	/* The name of this preference is somewhat of a misnomer.
	 Modern ciphers are always used, regardless of its value.
	 This preference defines whether the "deprecated" ciphers
	 are used as well. Whether we should prefer modern only. */

	return [RZUserDefaults() boolForKey:@"PreferModernCiphers"];
}

+ (BOOL)preferModernSockets
{
	return YES;
}

#pragma mark -
#pragma mark App Nap 

/* No longer a setting: App Nap is the system's to decide (+initPreferences
 removes Textual 7's "NSAppSleepDisabled") */
+ (BOOL)appNapEnabled
{
	return YES;
}

+ (BOOL)preventSleepWhileConnected
{
	return [RZUserDefaults() boolForKey:@"PreventSleepWhileConnected"];
}

+ (void)setPreventSleepWhileConnected:(BOOL)preventSleepWhileConnected
{
	[RZUserDefaults() setBool:preventSleepWhileConnected forKey:@"PreventSleepWhileConnected"];

	[RZNotificationCenter() postNotificationName:TPCPreferencesPreventSleepWhileConnectedChangedNotification object:nil];
}

#pragma mark -
#pragma mark Updates

#if TEXTUAL_BUILT_WITH_SPARKLE_ENABLED == 1
+ (BOOL)receiveBetaUpdates
{
	return [RZUserDefaults() boolForKey:@"ReceiveBetaUpdates"];
}
#endif

#pragma mark -
#pragma mark Developer Mode

+ (void)setDeveloperModeEnabled:(BOOL)developerModeEnabled
{
	[RZUserDefaults() setBool:developerModeEnabled forKey:@"TextualDeveloperEnvironment"];
}

+ (BOOL)developerModeEnabled
{
	return [RZUserDefaults() boolForKey:@"TextualDeveloperEnvironment"];
}

#pragma mark -
#pragma mark Theme

+ (void)setAppearance:(TXPreferredAppearance)appearance
{
	[RZUserDefaults() setUnsignedInteger:appearance forKey:@"Appearance"];
}

+ (TXPreferredAppearance)appearance
{
	return (TXPreferredAppearance)[RZUserDefaults() unsignedIntegerForKey:@"Appearance"];
}

+ (BOOL)invertSidebarColors
{
	return [RZUserDefaults() boolForKey:@"InvertSidebarColors"];
}

+ (NSString *)themeNameDefault
{
	return [self defaultPreferences][TPCPreferencesThemeNameDefaultsKey];
}

+ (NSString *)themeName
{
	return [RZUserDefaults() objectForKey:TPCPreferencesThemeNameDefaultsKey];
}

/* With the appearance on Automatic, the style while the Mac is dark; empty: the same style */
+ (nullable NSString *)themeNameForDarkMode
{
	NSString *value = [RZUserDefaults() stringForKey:TPCPreferencesThemeDarkModeNameDefaultsKey];

	return ((value.length > 0) ? value : nil);
}

+ (void)setThemeNameForDarkMode:(nullable NSString *)value
{
	[RZUserDefaults() setObject:(value ?: @"") forKey:TPCPreferencesThemeDarkModeNameDefaultsKey];
}

+ (void)setThemeName:(NSString *)value
{
	NSParameterAssert(value != nil);

	[RZUserDefaults() setObject:value forKey:TPCPreferencesThemeNameDefaultsKey];

	[RZUserDefaults() removeObjectForKey:TPCPreferencesThemeNameMissingLocallyDefaultsKey];
}

+ (void)setThemeNameWithExistenceCheck:(NSString *)value
{
	NSParameterAssert(value != nil);

	if ([themeController() themeExists:value]) {
		[self setThemeName:value];
	} else {
		[RZUserDefaults() setBool:YES forKey:TPCPreferencesThemeNameMissingLocallyDefaultsKey];
	}
}

+ (NSString *)themeChannelViewFontNameDefault
{
	return [self defaultPreferences][TPCPreferencesThemeFontNameDefaultsKey];
}

+ (NSString *)themeChannelViewFontName
{
	return [RZUserDefaults() objectForKey:TPCPreferencesThemeFontNameDefaultsKey];
}

+ (BOOL)themeChannelViewFontIsSystemFont
{
	return [[self themeChannelViewFontName] isEqualToString:TPCPreferencesThemeFontNameSystemFont];
}

/* The font panel names the system font ".AppleSystemUIFont" or ".SFNS-Regular"
 (or a weight of it): not a name WebKit or a later launch can use, so it's
 stored as the marker */
+ (BOOL)_fontNameIsSystemFont:(NSString *)fontName
{
	if ([fontName isEqualToString:TPCPreferencesThemeFontNameSystemFont] ||
		[fontName hasPrefix:@".AppleSystemUIFont"] ||
		[fontName isEqualToString:[NSFont systemFontOfSize:0].fontName])
	{
		return YES;
	}

	if ([fontName hasPrefix:@"."] == NO) {
		return NO;
	}

	NSString *familyName = [NSFont fontWithName:fontName size:0].familyName;

	return (familyName && [familyName isEqualToString:[NSFont systemFontOfSize:0].familyName]);
}

+ (void)setThemeChannelViewFontName:(NSString *)value
{
	NSParameterAssert(value != nil);

	if ([self _fontNameIsSystemFont:value]) {
		value = TPCPreferencesThemeFontNameSystemFont;
	}

	[RZUserDefaults() setObject:value forKey:TPCPreferencesThemeFontNameDefaultsKey];

	[RZUserDefaults() removeObjectForKey:TPCPreferencesThemeFontNameMissingLocallyDefaultsKey];
}

+ (void)setThemeChannelViewFontNameWithExistenceCheck:(NSString *)value
{
	NSParameterAssert(value != nil);

	if ([self _fontNameIsSystemFont:value] || [NSFont fontIsAvailable:value]) {
		[self setThemeChannelViewFontName:value];
	} else {
		[RZUserDefaults() setBool:YES forKey:TPCPreferencesThemeFontNameMissingLocallyDefaultsKey];
	}
}

+ (CGFloat)themeChannelViewFontSize
{
	return [RZUserDefaults() doubleForKey:@"Theme -> Font Size"];
}

+ (void)setThemeChannelViewFontSize:(CGFloat)value
{
	[RZUserDefaults() setDouble:value forKey:@"Theme -> Font Size"];
}

+ (nullable NSFont *)themeChannelViewFont
{
	if ([self themeChannelViewFontIsSystemFont]) {
		return [NSFont systemFontOfSize:[self themeChannelViewFontSize]];
	}

	return [NSFont fontWithName:[self themeChannelViewFontName]
						   size:[self themeChannelViewFontSize]];
}

+ (BOOL)themeChannelViewFontPreferenceUserConfigurable
{
	return [RZUserDefaults() boolForKey:@"Theme -> Channel Font Preference Enabled"];
}

+ (void)setThemeChannelViewFontPreferenceUserConfigurable:(BOOL)themeChannelViewFontPreferenceUserConfigurable
{
	[RZUserDefaults() registerDefault:@(themeChannelViewFontPreferenceUserConfigurable) forKey:@"Theme -> Channel Font Preference Enabled"];
}

+ (NSString *)themeNicknameFormatDefault
{
	return [self defaultPreferences][@"Theme -> Nickname Format"];
}

+ (NSString *)themeNicknameFormat
{
	return [RZUserDefaults() objectForKey:@"Theme -> Nickname Format"];
}

+ (void)setThemeNicknameFormat:(NSString *)value
{
	[RZUserDefaults() setObject:value forKey:@"Theme -> Nickname Format"];
}

+ (BOOL)themeNicknameFormatPreferenceUserConfigurable
{
	return [RZUserDefaults() boolForKey:@"Theme -> Nickname Format Preference Enabled"];
}

+ (void)setThemeNicknameFormatPreferenceUserConfigurable:(BOOL)themeNicknameFormatPreferenceUserConfigurable
{
	[RZUserDefaults() registerDefault:@(themeNicknameFormatPreferenceUserConfigurable) forKey:@"Theme -> Nickname Format Preference Enabled"];
}

+ (NSString *)themeTimestampFormatDefault
{
	return [self defaultPreferences][@"Theme -> Timestamp Format"];
}

+ (NSString *)themeTimestampFormat
{
	return [RZUserDefaults() objectForKey:@"Theme -> Timestamp Format"];
}

+ (void)setThemeTimestampFormat:(NSString *)value
{
	[RZUserDefaults() setObject:value forKey:@"Theme -> Timestamp Format"];
}

+ (BOOL)themeTimestampFormatPreferenceUserConfigurable
{
	return [RZUserDefaults() boolForKey:@"Theme -> Timestamp Format Preference Enabled"];
}

+ (void)setThemeTimestampFormatPreferenceUserConfigurable:(BOOL)themeTimestampFormatPreferenceUserConfigurable
{
	[RZUserDefaults() registerDefault:@(themeTimestampFormatPreferenceUserConfigurable) forKey:@"Theme -> Timestamp Format Preference Enabled"];
}

+ (nullable NSString *)themeUserStyleSheetRules
{
	return [RZUserDefaults() stringForKey:@"Theme -> User Style Sheet Rules"];
}

/* The rules are written inside the page's style element, which only "</" can
 end. Escaped, they can't close it and add HTML of their own; inside a CSS
 string, "<\/" still means "</". */
+ (nullable NSString *)themeUserStyleSheetRulesForStyleElement
{
	return [[self themeUserStyleSheetRules] stringByReplacingOccurrencesOfString:@"</" withString:@"<\\/"];
}

+ (void)setThemeUserStyleSheetRules:(nullable NSString *)themeUserStyleSheetRules
{
	[RZUserDefaults() setObject:themeUserStyleSheetRules forKey:@"Theme -> User Style Sheet Rules"];
}

/* No longer a setting: the main window is opaque */
+ (CGFloat)mainWindowTransparency
{
	return 1.0;
}

+ (BOOL)automaticallyReloadCustomThemesWhenTheyChange
{
	return [RZUserDefaults() boolForKey:@"AutomaticallyReloadCustomThemesWhenTheyChange"];
}

+ (BOOL)webKit2Enabled
{
	return YES;
}

+ (BOOL)webKit2ProcessPoolSizeLimited
{
	return NO;
}

/* No longer settings: no Force Touch previews of links, and the chat's own scrollers */
+ (BOOL)webKit2PreviewLinks
{
	return NO;
}

+ (BOOL)themeChannelViewUsesCustomScrollers
{
	return YES;
}

+ (TXChannelViewArrangement)channelViewArrangement
{
	return [RZUserDefaults() unsignedIntegerForKey:@"ChannelViewArrangement"];
}

#pragma mark -
#pragma mark Completion Suffix

+ (nullable NSString *)tabCompletionSuffix
{
	return [RZUserDefaults() stringForKey:@"Keyboard -> Tab Key Completion Suffix"];
}

+ (BOOL)tabCompletionDoNotAppendWhitespace
{
	return [RZUserDefaults() boolForKey:@"Tab Completion -> Do Not Use Whitespace for Missing Completion Suffix"];
}

+ (BOOL)tabCompletionCutForwardToFirstWhitespace
{
	return [RZUserDefaults() boolForKey:@"Tab Completion -> Completion Suffix Cut Forward Until Space"];
}

#pragma mark -
#pragma mark File Transfers

+ (TXFileTransferRequestReply)fileTransferRequestReplyAction
{
	return [RZUserDefaults() unsignedIntegerForKey:@"File Transfers -> File Transfer Request Reply Action"];
}

+ (TXFileTransferIPAddressMethodDetection)fileTransferIPAddressDetectionMethod
{
	return [RZUserDefaults() unsignedIntegerForKey:@"File Transfers -> File Transfer IP Address Detection Method"];
}

+ (BOOL)fileTransferRequestsAreReversed
{
	return [RZUserDefaults() boolForKey:@"File Transfers -> File Transfer Requests Use Reverse DCC"];
}

+ (BOOL)fileTransfersPreventIdleSystemSleep
{
	return [RZUserDefaults() boolForKey:@"File Transfers -> Idle System Sleep Prevented During File Transfer"];
}

+ (uint16_t)fileTransferPortRangeStart
{
	return [RZUserDefaults() unsignedShortForKey:@"File Transfers -> File Transfer Port Range Start"];
}

+ (void)setFileTransferPortRangeStart:(uint16_t)value
{
	[RZUserDefaults() setUnsignedShort:value forKey:@"File Transfers -> File Transfer Port Range Start"];
}

+ (uint16_t)fileTransferPortRangeEnd
{
	return [RZUserDefaults() unsignedShortForKey:@"File Transfers -> File Transfer Port Range End"];
}

+ (void)setFileTransferPortRangeEnd:(uint16_t)value
{
	[RZUserDefaults() setUnsignedShort:value forKey:@"File Transfers -> File Transfer Port Range End"];
}

+ (nullable NSString *)fileTransferManuallyEnteredIPAddress
{
	return [RZUserDefaults() stringForKey:@"File Transfers -> File Transfer Manually Entered IP Address"];
}

+ (nullable NSString *)fileTransferIPAddressInterfaceName
{
	return [RZUserDefaults() stringForKey:@"File Transfers -> File Transfer IP Address Interface Name"];
}

#pragma mark -
#pragma mark Max Log Lines

+ (NSUInteger)scrollbackSaveLimit
{
	return [RZUserDefaults() unsignedIntegerForKey:@"ScrollbackMaximumSavedLineCount"];
}

+ (NSUInteger)scrollbackVisibleLimit
{
	return [RZUserDefaults() unsignedIntegerForKey:@"ScrollbackMaximumVisibleLineCount"];
}

+ (void)setScrollbackVisibleLimit:(NSUInteger)scrollbackVisibleLimit
{
	[RZUserDefaults() setUnsignedInteger:scrollbackVisibleLimit forKey:@"ScrollbackMaximumVisibleLineCount"];
}

#pragma mark -
#pragma mark Notifications

+ (BOOL)soundIsMuted
{
	return [RZUserDefaults() boolForKey:@"Notification Sound Is Muted"];
}

+ (void)setSoundIsMuted:(BOOL)soundIsMuted
{
	[RZUserDefaults() setBool:soundIsMuted forKey:@"Notification Sound Is Muted"];
}

+ (nullable NSString *)keyForEvent:(TXNotificationType)event category:(NSString *)category
{
	NSParameterAssert(category != nil);

	NSString *returnValue = nil;

	switch (event) {
#define _dv(key, value)		case (key): { returnValue = (value); break; }

		_dv(TXNotificationTypeAddressBookMatch, @"NotificationType -> Address Book Match -> ")
		_dv(TXNotificationTypeChannelMessage, @"NotificationType -> Public Message -> ")
		_dv(TXNotificationTypeChannelNotice, @"NotificationType -> Public Notice -> ")
		_dv(TXNotificationTypeConnect, @"NotificationType -> Connected -> ")
		_dv(TXNotificationTypeDisconnect, @"NotificationType -> Disconnected -> ")
		_dv(TXNotificationTypeHighlight, @"NotificationType -> Highlight -> ")
		_dv(TXNotificationTypeInvite, @"NotificationType -> Channel Invitation -> ")
		_dv(TXNotificationTypeKick, @"NotificationType -> Kicked from Channel -> ")
		_dv(TXNotificationTypeNewPrivateMessage, @"NotificationType -> Private Message (New) -> ")
		_dv(TXNotificationTypePrivateMessage, @"NotificationType -> Private Message -> ")
		_dv(TXNotificationTypePrivateNotice, @"NotificationType -> Private Notice -> ")
		_dv(TXNotificationTypeFileTransferSendSuccessful, @"NotificationType -> Successful File Transfer (Sending) -> ")
		_dv(TXNotificationTypeFileTransferReceiveSuccessful, @"NotificationType -> Successful File Transfer (Receiving) -> ")
		_dv(TXNotificationTypeFileTransferSendFailed, @"NotificationType -> Failed File Transfer (Sending) -> ")
		_dv(TXNotificationTypeFileTransferReceiveFailed, @"NotificationType -> Failed File Transfer (Receiving) -> ")
		_dv(TXNotificationTypeFileTransferReceiveRequested, @"NotificationType -> File Transfer Request -> ")
		_dv(TXNotificationTypeUserJoined, @"NotificationType -> User Joined -> ")
		_dv(TXNotificationTypeUserParted, @"NotificationType -> User Parted -> ")
		_dv(TXNotificationTypeUserDisconnected, @"NotificationType -> User Disconnected -> ")
		_dv(TXNotificationTypeReaction, @"NotificationType -> Reaction -> ")

#undef _dv
	}

	if (returnValue == nil) {
		return nil;
	}

	return [returnValue stringByAppendingString:category];
}

+ (nullable NSString *)soundForEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Sound"];

	if (eventKey == nil) {
		return nil;
	}

	return [RZUserDefaults() stringForKey:eventKey];
}

+ (void)setSound:(nullable NSString *)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Sound"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setObject:value forKey:eventKey];
}

+ (BOOL)notificationEnabledForEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Enabled"];

	if (eventKey == nil) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (void)setNotificationEnabled:(BOOL)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Enabled"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setBool:value forKey:eventKey];
}

+ (BOOL)disabledWhileAwayForEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Disable While Away"];

	if (eventKey == nil) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (void)setDisabledWhileAway:(BOOL)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Disable While Away"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setBool:value forKey:eventKey];
}

+ (BOOL)bounceDockIconForEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Bounce Dock Icon"];

	if (eventKey == nil) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (void)setBounceDockIcon:(BOOL)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Bounce Dock Icon"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setBool:value forKey:eventKey];
}

+ (BOOL)bounceDockIconRepeatedlyForEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Bounce Dock Icon Repeatedly"];

	if (eventKey == nil) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (void)setBounceDockIconRepeatedly:(BOOL)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Bounce Dock Icon Repeatedly"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setBool:value forKey:eventKey];
}

+ (BOOL)speakEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Speak"];

	if (eventKey == nil) {
		return NO;
	}

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (void)setEventIsSpoken:(BOOL)value forEvent:(TXNotificationType)event
{
	NSString *eventKey = [self keyForEvent:event category:@"Speak"];

	if (eventKey == nil) {
		return;
	}

	[RZUserDefaults() setBool:value forKey:eventKey];
}

+ (BOOL)onlySpeakEventsForSelection
{
	return [RZUserDefaults() boolForKey:@"OnlySpeakNotificationsForSelection"];
}

+ (BOOL)channelMessageSpeakChannelName
{
	NSString *eventKey = [self keyForEvent:TXNotificationTypeChannelMessage category:@"Speak Channel Name"];

	return [RZUserDefaults() boolForKey:eventKey];
}

+ (BOOL)channelMessageSpeakNickname
{
	NSString *eventKey = [self keyForEvent:TXNotificationTypeChannelMessage category:@"Speak Nickname"];

	return [RZUserDefaults() boolForKey:eventKey];
}

#pragma mark -
#pragma mark World

+ (nullable NSArray<NSDictionary *> *)clientList
{
	/* Only a list: anything else (a damaged file) is treated as no servers */
	return [RZUserDefaults() arrayForKey:IRCWorldClientListDefaultsKey];
}

+ (void)setClientList:(nullable NSArray<NSDictionary *> *)clientList
{
	[RZUserDefaults() setObject:clientList forKey:IRCWorldClientListDefaultsKey];
}

+ (nullable NSArray<NSDictionary *> *)bouncerAccounts
{
	return [RZUserDefaults() arrayForKey:IRCWorldBouncerAccountsDefaultsKey];
}

+ (void)setBouncerAccounts:(nullable NSArray<NSDictionary *> *)bouncerAccounts
{
	/* Nothing saved until there is an account */
	if (bouncerAccounts.count == 0) {
		[RZUserDefaults() removeObjectForKey:IRCWorldBouncerAccountsDefaultsKey];

		return;
	}

	[RZUserDefaults() setObject:bouncerAccounts forKey:IRCWorldBouncerAccountsDefaultsKey];
}

#pragma mark -
#pragma mark Keywords

static NSArray<NSString *> *_excludeKeywords = nil;
static NSArray<NSString *> *_matchKeywords = nil;
static NSArray<IRCHighlightKeyword *> *_excludeKeywordEntries = nil;
static NSArray<IRCHighlightKeyword *> *_matchKeywordEntries = nil;

+ (void)_loadExcludeKeywords
{
	NSArray *keywordArrayIn = [RZUserDefaults() arrayForKey:@"Highlight List -> Excluded Matches"];

	_excludeKeywordEntries = [IRCHighlightKeyword keywordsWithDictionaries:keywordArrayIn defaultMatchType:TXNicknameHighlightMatchTypePartial];

	_excludeKeywords = [_excludeKeywordEntries valueForKey:@"keyword"];
}

+ (void)_loadMatchKeywords
{
	NSArray *keywordArrayIn = [RZUserDefaults() arrayForKey:@"Highlight List -> Primary Matches"];

	_matchKeywordEntries = [IRCHighlightKeyword keywordsWithDictionaries:keywordArrayIn defaultMatchType:[self highlightMatchingMethod]];

	_matchKeywords = [_matchKeywordEntries valueForKey:@"keyword"];
}

/* Empty rows go (an empty highlight word limited to people stays: every
 message from them), the rest is sorted; a keyword's limits and sound stay.
 A highlight word without a match type gets Settings' method, which was
 every word's before they had their own. */
+ (void)_cleanUpKeywords:(NSString *)key
{
	BOOL excluded = [key isEqualToString:@"Highlight List -> Excluded Matches"];

	NSArray *keywordArrayIn = [RZUserDefaults() arrayForKey:key];

	if (keywordArrayIn == nil) {
		return;
	}

	NSMutableArray<NSDictionary *> *keywordArrayOut = [NSMutableArray array];

	for (NSDictionary *keyword in keywordArrayIn) {
		if ([keyword isKindOfClass:[NSDictionary class]] == NO) {
			continue;
		}

		NSString *s = keyword[IRCHighlightKeywordStringKey];

		if ([s isKindOfClass:[NSString class]] == NO) {
			continue;
		}

		if (s.length == 0 && (excluded || [keyword[IRCHighlightKeywordNicknamesKey] count] == 0)) {
			continue;
		}

		NSMutableDictionary *keywordOut = [keyword mutableCopy];

		if (excluded == NO && [keywordOut[IRCHighlightKeywordMatchTypeKey] isKindOfClass:[NSNumber class]] == NO) {
			keywordOut[IRCHighlightKeywordMatchTypeKey] = @([self highlightMatchingMethod]);
		}

		[keywordArrayOut addObject:keywordOut];
	}

	[keywordArrayOut sortUsingComparator:^NSComparisonResult(NSDictionary *keyword1, NSDictionary *keyword2) {
		return [keyword1[IRCHighlightKeywordStringKey] caseInsensitiveCompare:keyword2[IRCHighlightKeywordStringKey]];
	}];

	if ([keywordArrayOut isEqualToArray:keywordArrayIn]) {
		return;
	}

	[RZUserDefaults() setObject:keywordArrayOut forKey:key];
}

+ (void)cleanUpHighlightKeywords
{
	[self _cleanUpKeywords:@"Highlight List -> Primary Matches"];

	[self _cleanUpKeywords:@"Highlight List -> Excluded Matches"];
}

+ (nullable NSArray<NSString *> *)highlightMatchKeywords
{
	return _matchKeywords;
}

+ (nullable NSArray<NSString *> *)highlightExcludeKeywords
{
	return _excludeKeywords;
}

+ (nullable NSArray<IRCHighlightKeyword *> *)highlightMatchKeywordEntries
{
	return _matchKeywordEntries;
}

+ (nullable NSArray<IRCHighlightKeyword *> *)highlightExcludeKeywordEntries
{
	return _excludeKeywordEntries;
}

/* A server's own keywords (Textual 7, or a plugin) join the global lists
 once; the caller saves the server's configuration without them */
+ (void)moveServerHighlightConditions:(NSArray<IRCHighlightMatchCondition *> *)conditions clientId:(NSString *)clientId
{
	NSParameterAssert(conditions != nil);
	NSParameterAssert(clientId != nil);

	if (conditions.count == 0) {
		return;
	}

	NSArray *matchEntries = [RZUserDefaults() arrayForKey:@"Highlight List -> Primary Matches"];
	NSArray *excludeEntries = [RZUserDefaults() arrayForKey:@"Highlight List -> Excluded Matches"];

	matchEntries = [IRCHighlightKeyword entries:matchEntries mergingServerConditions:conditions excluded:NO clientId:clientId];
	excludeEntries = [IRCHighlightKeyword entries:excludeEntries mergingServerConditions:conditions excluded:YES clientId:clientId];

	[RZUserDefaults() setObject:matchEntries forKey:@"Highlight List -> Primary Matches"];
	[RZUserDefaults() setObject:excludeEntries forKey:@"Highlight List -> Excluded Matches"];

	[self cleanUpHighlightKeywords];
}

#pragma mark -
#pragma mark Key-Value Observing

+ (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context
{
	if ([key isEqualToString:@"Highlight List -> Primary Matches"]) {
		[self _loadMatchKeywords];
	} else if ([key isEqualToString:@"Highlight List -> Excluded Matches"]) {
		[self _loadExcludeKeywords];
	}
}

#pragma mark -
#pragma mark Migration

+ (void)_migrateWorldControllerToVersion600
{
#define _defaultsKey @"TPCPreferences -> Migration -> World Controller Migrated (600)"

	if ([RZUserDefaults() boolForKey:@"World Controller Migrated (600)"]) {
		[RZUserDefaults() removeObjectForKey:@"World Controller Migrated (600)"];

		[RZUserDefaults() setBool:YES forKey:_defaultsKey];
	}

	if ([RZUserDefaults() boolForKey:_defaultsKey]) {
		return;
	}

	NSDictionary *worldController = [RZUserDefaults() dictionaryForKey:@"World Controller"];

	NSArray<NSDictionary *> *clientList = [worldController arrayForKey:@"clients"];

	if (clientList.count > 0) {
		[self setClientList:clientList];
	}

	BOOL soundIsMuted = [worldController boolForKey:@"soundIsMuted"];

	if (soundIsMuted) {
		[self setSoundIsMuted:soundIsMuted];
	}

	[RZUserDefaults() setBool:YES forKey:_defaultsKey];

#undef _defaultsKey
}

#if TEXTUAL_BUILT_WITH_SPARKLE_ENABLED == 1
+ (void)_migrateSparkleConfigurationToVersion601
{

#define _defaultsKey @"TPCPreferences -> Migration -> Sparkle (601)"

	BOOL sparkleMigrated = [RZUserDefaults() boolForKey:_defaultsKey];

	if (sparkleMigrated) {
		return;
	}

	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"SUEnableAutomaticChecks"];

	[RZUserDefaults() setBool:YES forKey:_defaultsKey];

#undef _defaultsKey

}
#endif

+ (void)_migrateNicknameColorOverridesToVersion722
{
	/* Migrate from database that used NSArchiver to one that uses NSKeyedArchiver. */

#define _defaultsKey	@"TPCPreferences -> Migration -> Nickname Color Style Overrides"

	BOOL overridesMigrated = [RZUserDefaults() boolForKey:_defaultsKey];

	if (overridesMigrated) {
		return;
	}

	[TPCNicknameColorStyleGenerator migrateNicknameColorStyleOverrides];

	[RZUserDefaults() setBool:YES forKey:_defaultsKey];

#undef _defaultsKey

}

/* Textual 7's Caffeine extension became a built-in preference (Textual 8) */
+ (void)migrateCaffeinePreference
{
	NSString *extensionKey = @"Private Extension Store -> Caffeine Extension -> Prevent Sleep";

	if ([RZUserDefaults() objectForKey:extensionKey] == nil) {
		return;
	}

	/* Runs once: the extension's key is removed afterwards */
	[RZUserDefaults() setBool:[RZUserDefaults() boolForKey:extensionKey] forKey:@"PreventSleepWhileConnected"];

	[RZUserDefaults() removeObjectForKey:extensionKey];
}

+ (void)_migrateAppearanceToVersion7011 /* 7.0.11 turned into 7.1.0 */
{

#define _defaultsKey @"TPCPreferences -> Migration -> Appearance (7011)"

	BOOL appearanceMigrated = [RZUserDefaults() boolForKey:_defaultsKey];

	if (appearanceMigrated) {
		return;
	}

	BOOL invertSidebarColors = [self invertSidebarColors];

	if (invertSidebarColors) {
		[self setAppearance:TXPreferredAppearanceDark];
	}

	[RZUserDefaults() setBool:YES forKey:_defaultsKey];

#undef _defaultsKey

}

#pragma mark -
#pragma mark Dynamic Defaults 

+ (void)registerWebKit2DynamicDefaults
{
	/* The WebKit2 Web Inspector cannot work attached to Textual's main window.
	 Whose fault this is isn't clear, but I do not have time to take a deep
	 look at it at this time. To fix it temporarily, we always force it as
	 window. To prevent the user breaking Textual by attaching it, we force
	 reset the default here, every run. */

	[[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"__WebInspectorPageGroupLevel1__.WebKit2InspectorStartsAttached"];
}

+ (void)registerPreferencesDictionaryVersion
{
	/* We do not allow Textual to register a version lower than what is 
	 already set so that if the user opens an older version, we do not
	 perform migrations more than once. Probably would have been smart
	 to do this from the beginning. */
	if ([RZUserDefaults() integerForKey:@"TPCPreferencesDictionaryVersion"] >= TPCPreferencesDictionaryVersion) {
		return;
	}

	[RZUserDefaults() setUnsignedInteger:TPCPreferencesDictionaryVersion forKey:@"TPCPreferencesDictionaryVersion"];
}

#pragma mark -
#pragma mark Initialization

+ (NSDictionary<NSString *, id> *)defaultPreferences
{
	/* Note added October 2017:

	 I wrote this code a year ago and today (when the note was written),
	 I took another look at it. 95% of defaults are registered with
	 RZUserDefaults, not NSUserDefaults. So why has this code never
	 created a problem?

	 After performing more research, it turns out the registration domain
	 is app wide. It doesn't care which instance of NSUserDefaults you
	 set it on or read it from. It will be consistent app wide.

	 This is nothing exciting. I documenting this more for my own sanity. */

	return [RZUserDefaults() volatileDomainForName:NSRegistrationDomain];
}

+ (void)registerDynamicDefaults
{
	[self _populateDefaultNickname];

	[self registerWebKit2DynamicDefaults];

	[self registerPreferencesDictionaryVersion];
}

+ (void)registerDefaults
{
	NSDictionary *defaults =
	[TPCResourceManager dictionaryFromResources:@"RegisteredUserDefaults" inDirectory:@"Preferences" cacheValue:NO];

	[RZUserDefaults() registerDefaults:defaults];

	[self registerDynamicDefaults];
}

+ (void)initPreferences
{
	[TPCApplicationInfo incrementApplicationRunCount];

	// ====================================================== //

	[self registerDefaults];

	[self _migrateWorldControllerToVersion600];

#if TEXTUAL_BUILT_WITH_SPARKLE_ENABLED == 1
	[self _migrateSparkleConfigurationToVersion601];
#endif

	[self _migrateAppearanceToVersion7011];

	[self _migrateNicknameColorOverridesToVersion722];

	[self migrateCaffeinePreference];

	[self migrateGeneralEventPreference];

	[self migrateInlineMediaLimits];

	[self migrateMemberListWidth];

	[self cleanUpHighlightKeywords];

	/* App Nap is no longer a setting: a choice to turn it off made in Textual 7 goes */
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"NSAppSleepDisabled"];

	[TPCPathInfo startUsingTranscriptFolderURL];

	[RZUserDefaults() addObserver:(id)self forKeyPath:@"Highlight List -> Excluded Matches" options:NSKeyValueObservingOptionNew context:NULL];
	[RZUserDefaults() addObserver:(id)self forKeyPath:@"Highlight List -> Primary Matches" options:NSKeyValueObservingOptionNew context:NULL];

	[self _loadExcludeKeywords];
	[self _loadMatchKeywords];
}

#pragma mark -
#pragma mark NSTextView Preferences

+ (BOOL)textFieldAutomaticSpellCheck
{
	return [RZUserDefaults() boolForKey:@"TextFieldAutomaticSpellCheck"];
}

+ (void)setTextFieldAutomaticSpellCheck:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldAutomaticSpellCheck"];
}

+ (BOOL)textFieldAutomaticGrammarCheck
{
	return [RZUserDefaults() boolForKey:@"TextFieldAutomaticGrammarCheck"];
}

+ (void)setTextFieldAutomaticGrammarCheck:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldAutomaticGrammarCheck"];
}

+ (BOOL)textFieldAutomaticSpellCorrection
{
	return [RZUserDefaults() boolForKey:@"TextFieldAutomaticSpellCorrection"];
}

+ (void)setTextFieldAutomaticSpellCorrection:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldAutomaticSpellCorrection"];
}

+ (BOOL)textFieldSmartCopyPaste
{
	return [RZUserDefaults() boolForKey:@"TextFieldSmartCopyPaste"];
}

+ (void)setTextFieldSmartCopyPaste:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldSmartCopyPaste"];
}

+ (BOOL)textFieldSmartQuotes
{
	return [RZUserDefaults() boolForKey:@"TextFieldSmartQuotes"];
}

+ (void)setTextFieldSmartQuotes:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldSmartQuotes"];
}

+ (BOOL)textFieldSmartDashes
{
	return [RZUserDefaults() boolForKey:@"TextFieldSmartDashes"];
}

+ (void)setTextFieldSmartDashes:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldSmartDashes"];
}

+ (BOOL)textFieldSmartLinks
{
	return [RZUserDefaults() boolForKey:@"TextFieldSmartLinks"];
}

+ (void)setTextFieldSmartLinks:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldSmartLinks"];
}

+ (BOOL)textFieldDataDetectors
{
	return [RZUserDefaults() boolForKey:@"TextFieldDataDetectors"];
}

+ (void)setTextFieldDataDetectors:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldDataDetectors"];
}

+ (BOOL)textFieldTextReplacement
{
	return [RZUserDefaults() boolForKey:@"TextFieldTextReplacement"];
}

+ (void)setTextFieldTextReplacement:(BOOL)value
{
	[RZUserDefaults() setBool:value forKey:@"TextFieldTextReplacement"];
}

@end

NS_ASSUME_NONNULL_END
