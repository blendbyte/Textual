/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2010 - 2019 Codeux Software, LLC & respective contributors.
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

#import "TPCPreferencesPrivate.h"
#import "TPCPreferencesLocal.h"

@class IRCHighlightKeyword, IRCHighlightMatchCondition;

NS_ASSUME_NONNULL_BEGIN

TEXTUAL_EXTERN NSNotificationName const TPCPreferencesPreventSleepWhileConnectedChangedNotification;

TEXTUAL_EXTERN NSString * const TPCPreferencesGeneralEventDisplayDefaultsKey;
TEXTUAL_EXTERN NSString * const TPCPreferencesGeneralEventCheckboxDefaultsKey; // Textual 7's, before Show / Collapse / Hide

TEXTUAL_EXTERN NSString * const TPCPreferencesShowInlineMediaDefaultsKey;

/* Suggestions while typing, per kind (TVCInputCompletionKind order):
 nicknames, channels, commands, emoji */
TEXTUAL_EXTERN NSArray<NSString *> *TPCPreferencesInputCompletionDefaultsKeys(void);

TEXTUAL_EXTERN NSString * const TPCPreferencesInputMarkdownDefaultsKey; // Markdown when sending

/* How long the message archive keeps messages, in days */
TEXTUAL_EXTERN NSString * const TPCPreferencesMessageArchiveKeepPeriodDefaultsKey;

typedef NS_ENUM(NSInteger, TPCMessageArchiveKeepPeriod) {
	TPCMessageArchiveKeepPeriodOff = -1, // nothing kept
	TPCMessageArchiveKeepPeriodForever = 0,
	TPCMessageArchiveKeepPeriodTwoWeeks = 14,
	TPCMessageArchiveKeepPeriodThirtyDays = 30,
	TPCMessageArchiveKeepPeriodNinetyDays = 90,
	TPCMessageArchiveKeepPeriodHalfYear = 180,
	TPCMessageArchiveKeepPeriodOneYear = 365,
	TPCMessageArchiveKeepPeriodTwoYears = 730
};

/* Where the input field is: across the window, or under the chat only,
 with the server and member lists running down to the window's bottom */
typedef NS_ENUM(NSUInteger, TXInputFieldPlacement) {
	TXInputFieldPlacementWindow = 0,
	TXInputFieldPlacementChat = 1
};

typedef NS_ENUM(NSUInteger, TXInlineMediaDomainRuleMode) {
	TXInlineMediaDomainRuleModeExcept = 0, // links from every site except those listed
	TXInlineMediaDomainRuleModeOnly = 1 // links only from the sites listed
};

@interface TPCPreferences (TPCPreferencesLocalPrivate)
+ (void)initPreferences;

/* "Guest" and a random number, which nobody chose. The number is a new one at
 each launch, so a saved server's isn't defaultNickname. */
+ (BOOL)isAutomaticNickname:(NSString *)nickname;

/* Textual 7's Caffeine extension setting becomes "PreventSleepWhileConnected" (once) */
+ (void)migrateCaffeinePreference;

/* Posts TPCPreferencesPreventSleepWhileConnectedChangedNotification */
+ (void)setPreventSleepWhileConnected:(BOOL)preventSleepWhileConnected;

+ (void)setDeveloperModeEnabled:(BOOL)developerModeEnabled;





+ (void)setLocationToSendNotices:(TXNoticeSendLocation)locationToSendNotices;

+ (void)setAppearance:(TXPreferredAppearance)appearance;

+ (void)setThemeName:(NSString *)value;

/* Settings › Appearance › "In dark mode use": nil for the same style */
@property (class, copy, nullable) NSString *themeNameForDarkMode;
+ (void)setThemeNameWithExistenceCheck:(NSString *)value;

+ (void)setThemeChannelViewFontName:(NSString *)value;
+ (void)setThemeChannelViewFontNameWithExistenceCheck:(NSString *)value;

+ (void)setThemeChannelViewFontSize:(CGFloat)value;

+ (void)setThemeNicknameFormatPreferenceUserConfigurable:(BOOL)themeNicknameFormatPreferenceUserConfigurable;
+ (void)setThemeTimestampFormatPreferenceUserConfigurable:(BOOL)themeTimestampFormatPreferenceUserConfigurable;
+ (void)setThemeChannelViewFontPreferenceUserConfigurable:(BOOL)themeChannelViewFontPreferenceUserConfigurable;

+ (void)setThemeUserStyleSheetRules:(nullable NSString *)themeUserStyleSheetRules;

/* What goes into a chat page */
+ (nullable NSString *)themeUserStyleSheetRulesForStyleElement;

+ (void)setScrollbackVisibleLimit:(NSUInteger)scrollbackVisibleLimit;


/* Away after this long without keyboard, mouse or trackpad input (0: never) */
@property (class, readonly) NSUInteger awayAfterInactivityMinutes;

@property (class, readonly) BOOL inputMarkdownEnabled;

@property (class, readonly) TXInputFieldPlacement inputFieldPlacement;

/* Muted channels and networks still notify highlights */
@property (class, readonly) BOOL highlightsNotifyWhenMuted;
@property (class, readonly) BOOL repliesCountAsHighlights;

/* The server and member lists' size: their fonts, badges and rows, 1.0 for Standard */
@property (class, readonly) CGFloat listTextScale;

/* "Automatically ignore highlight spam": a message naming this many people in the channel or more */
@property (readonly, class) NSUInteger massHighlightThreshold;

+ (BOOL)inputCompletionEnabledForKind:(NSUInteger)kind;

/* Inline media: services turned off by name (+[ICPCoreMedia serviceNames]),
 web page cards, audio, and which sites' links are previewed */
@property (class, copy) NSArray<NSString *> *inlineMediaDisabledServices;
+ (BOOL)inlineMediaServiceIsEnabled:(NSString *)serviceName;
+ (void)setInlineMediaService:(NSString *)serviceName enabled:(BOOL)enabled;

+ (void)setInlineMediaWebPageCards:(BOOL)inlineMediaWebPageCards;

@property (class, readonly) BOOL inlineMediaAudio;

@property (class, readonly) TXInlineMediaDomainRuleMode inlineMediaDomainRuleMode;
@property (class, copy) NSArray<NSString *> *inlineMediaDomains; // normalized: "example.com"

/* "https://www.Example.com/x" → "www.example.com", "*.example.com" → "example.com"; nil if not a domain */
+ (nullable NSString *)normalizedInlineMediaDomain:(NSString *)domain;
+ (NSArray<NSString *> *)normalizedInlineMediaDomains:(NSArray *)domains; // non-strings and invalid entries dropped

/* Textual 7's limits: "Only inline images and videos" turns every
 service card and web page cards off; the limits are removed */
+ (void)migrateInlineMediaLimits;

+ (void)setMessageGroupingStyle:(TVCLogLineGroupingStyle)messageGroupingStyle;

/* How close together the lines sit (Settings › Appearance), for styles that
 support it: Standard is each style's own look */
typedef NS_ENUM(NSUInteger, TPCMessageSpacing) {
	TPCMessageSpacingCompact = 0,
	TPCMessageSpacingStandard,
	TPCMessageSpacingRoomy
};

@property (class, readonly) TPCMessageSpacing messageSpacing;

/* Event messages, per kind (Preferences → Style → Events): shown, dimmed or
 hidden in the chat view (hidden ones are still printed and stored, so showing
 them again brings the earlier ones back), and runs of joins, parts, quits,
 nickname and away changes collapsed into one line */
typedef NS_ENUM(NSUInteger, TPCEventKind) {
	TPCEventKindJoins = 0,
	TPCEventKindParts,
	TPCEventKindQuits,
	TPCEventKindNicknameChanges,
	TPCEventKindAwayChanges,
	TPCEventKindKicks,
	TPCEventKindModeChanges,
	TPCEventKindTopicChanges,
	TPCEventKindDisconnects, // in channels; the server console shows them all
	TPCEventKindCount
};

typedef NS_ENUM(NSUInteger, TPCEventDisplay) {
	TPCEventDisplayShow = 0,
	TPCEventDisplayDim,
	TPCEventDisplayHide
};

+ (TPCEventDisplay)eventDisplayForKind:(TPCEventKind)kind;
+ (void)setEventDisplay:(TPCEventDisplay)display forKind:(TPCEventKind)kind;

@property (class, readonly) BOOL collapseEvents;
+ (void)setCollapseEvents:(BOOL)collapseEvents;

/* For the chat view: line type ("join", "away", …) → "show", "dim" or "hide" */
@property (class, readonly, copy) NSDictionary<NSString *, NSString *> *eventDisplayByLineType;

/* Show / Collapse / Hide as the one setting before, onto the kinds */
+ (void)setGeneralEventDisplay:(TXGeneralEventDisplay)generalEventDisplay;

+ (void)migrateGeneralEventPreference;
+ (TXGeneralEventDisplay)generalEventDisplayForCheckboxValue:(nullable id)checkboxValue;

+ (void)setThemeNicknameFormat:(NSString *)value;
+ (void)setThemeTimestampFormat:(NSString *)value;

+ (void)setSoundIsMuted:(BOOL)soundIsMuted;

+ (void)setSound:(nullable NSString *)value forEvent:(TXNotificationType)event;

+ (void)setNotificationEnabled:(BOOL)value forEvent:(TXNotificationType)event;
+ (void)setDisabledWhileAway:(BOOL)value forEvent:(TXNotificationType)event;
+ (void)setBounceDockIcon:(BOOL)value forEvent:(TXNotificationType)event;
+ (void)setBounceDockIconRepeatedly:(BOOL)value forEvent:(TXNotificationType)event;
+ (void)setEventIsSpoken:(BOOL)value forEvent:(TXNotificationType)event;

+ (nullable NSString *)keyForEvent:(TXNotificationType)event category:(NSString *)category;

+ (void)setFileTransferPortRangeStart:(uint16_t)value;
+ (void)setFileTransferPortRangeEnd:(uint16_t)value;


+ (void)setClientList:(nullable NSArray<NSDictionary *> *)clientList;

/* Bouncer accounts (IRCBouncerAccount dictionaries), saved by IRCWorld with the server list */
+ (nullable NSArray<NSDictionary *> *)bouncerAccounts;
+ (void)setBouncerAccounts:(nullable NSArray<NSDictionary *> *)bouncerAccounts;

+ (void)cleanUpHighlightKeywords;

/* How the own nickname matches, and new words start: whole word or part of a word */
+ (TXNicknameHighlightMatchType)highlightNicknameMatchingMethod;

+ (void)setSendTypingNotifications:(BOOL)sendTypingNotifications;

/* Settings › General "Away message", else "Be back later": for display sleep,
 inactivity and /away without text */
@property (class, readonly, copy) NSString *awayMessage;

/* Browse Channels "At least N people" (0 = any size), chosen in that window */
@property (class, readonly) NSUInteger channelListMinimumPeople;

/* Settings › General "Come back when I send a message" */
@property (class, readonly) BOOL comeBackWhenSendingMessage;

/* Join, part and quit lines with user@host ("alice (~a@host) joined the channel") */
@property (class, readonly) BOOL showAddressesInJoinsAndParts;

/* "Show when others are typing": off, the indicator is never drawn (who is typing is still kept) */
@property (class) BOOL showTypingNotifications;

/* Preferences › History */
@property (class, readonly) TPCMessageArchiveKeepPeriod messageArchiveKeepPeriod;
+ (void)setMessageArchiveKeepPeriod:(TPCMessageArchiveKeepPeriod)messageArchiveKeepPeriod;

/* Channels and private messages kept in Window → Sort Channel List's order */
@property (class, readonly) BOOL keepChannelListSorted;
+ (void)setKeepChannelListSorted:(BOOL)keepChannelListSorted;

/* The keyword lists with their limits and sounds */
@property (class, readonly, copy, nullable) NSArray<IRCHighlightKeyword *> *highlightMatchKeywordEntries;
@property (class, readonly, copy, nullable) NSArray<IRCHighlightKeyword *> *highlightExcludeKeywordEntries;

+ (void)moveServerHighlightConditions:(NSArray<IRCHighlightMatchCondition *> *)conditions clientId:(NSString *)clientId;

+ (void)setTextFieldAutomaticSpellCheck:(BOOL)value;
+ (void)setTextFieldAutomaticGrammarCheck:(BOOL)value;
+ (void)setTextFieldAutomaticSpellCorrection:(BOOL)value;
+ (void)setTextFieldSmartCopyPaste:(BOOL)value;
+ (void)setTextFieldSmartQuotes:(BOOL)value;
+ (void)setTextFieldSmartDashes:(BOOL)value;
+ (void)setTextFieldSmartLinks:(BOOL)value;
+ (void)setTextFieldDataDetectors:(BOOL)value;
+ (void)setTextFieldTextReplacement:(BOOL)value;

@end

NS_ASSUME_NONNULL_END
