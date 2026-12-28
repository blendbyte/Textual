/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * * Copyright (c) 2008 - 2010 Satoshi Nakagawa <psychs AT limechat DOT net>
 * * Copyright (c) 2010 - 2020 Codeux Software, LLC & respective contributors.
 *      Please see Acknowledgements.pdf for additional information.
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

#import <objc/message.h>
#import "NSObjectHelperPrivate.h"
#import "NSStringHelper.h"
#import "TPCApplicationInfo.h"
#import "TPCPathInfo.h"
#import "TPCPreferencesLocalPrivate.h"
#import "TPCPreferencesUserDefaults.h"
#import "TPCResourceManager.h"
#import "TPCThemeController.h"
#import "TPCTheme.h"
#import "THOPluginDispatcherPrivate.h"
#import "THOPluginManagerPrivate.h"
#import "THOPluginProtocol.h"
#import "TLOFileLoggerPrivate.h"
#import "TLOInputHistoryPrivate.h"
#import "TLOLocalization.h"
#import "TLONotificationControllerPrivate.h"
#import "TLOpenLink.h"
#import "TLOSoundPlayer.h"
#import "TLOSpeechSynthesizerPrivate.h"
#import "TLOSpokenNotificationPrivate.h"
#import "TLOTimer.h"
#import "TXGlobalModelsPrivate.h"
#import "TXMasterControllerPrivate.h"
#import "TXMenuControllerPrivate.h"
#import "TXWindowControllerPrivate.h"
#import "TVCDockIconPrivate.h"
#import "TVCLogControllerPrivate.h"
#import "TVCLogControllerInlineMediaServicePrivate.h"
#import "TVCLogControllerOperationQueuePrivate.h"
#import "TVCLogLinePrivate.h"
#import "TVCLogRenderer.h"
#import "TVCLogViewPrivate.h"
#import "TVCMainWindowPrivate.h"
#import "TVCMainWindowTextViewPrivate.h"
#import "TVCServerListPrivate.h"
#import "TDCAlert.h"
#import "TDCChannelBanListSheetPrivate.h"
#import "TDCFileTransferDialogPrivate.h"
#import "TDCFileTransferDialogTransferControllerPrivate.h"
#import "TDCServerChannelListDialogPrivate.h"
#import "IRC.h"
#import "IRCAddressBook.h"
#import "IRCAddressBookMatchCachePrivate.h"
#import "IRCAddressBookUserTrackingPrivate.h"
#import "IRCChannelConfig.h"
#import "IRCChannelModePrivate.h"
#import "IRCChannelUserPrivate.h"
#import "IRCChannelPrivate.h"
#import "IRCClientConfigPrivate.h"
#import "IRCClientRequestedCommandsPrivate.h"
#import "IRCColorFormatPrivate.h"
#import "IRCConnectionPrivate.h"
#import "IRCConnectionConfig.h"
#import "IRCConnectionErrors.h"
#import "IRCExtrasPrivate.h"
#import "IRCHighlightLogEntryPrivate.h"
#import "IRCHighlightMatchCondition.h"
#import "IRCISupportInfoPrivate.h"
#import "IRCMessagePrivate.h"
#import "IRCMessageBatchPrivate.h"
#import "IRCModeInfo.h"
#import "IRCPrefix.h"
#import "IRCNumerics.h"
#import "IRCSendingMessage.h"
#import "IRCServerPrivate.h"
#import "IRCTimedCommandPrivate.h"
#import "IRCTreeItemPrivate.h"
#import "IRCUserPrivate.h"
#import "IRCUserRelationsPrivate.h"
#import "IRCWorldPrivate.h"
#import "IRCUserListPrivate.h"
#import "IRCClientInternal.h"
#import "IRCStrictTransportSecurityPrivate.h"

NS_ASSUME_NONNULL_BEGIN

@implementation IRCClient (Connection)

#pragma mark -
#pragma mark IRCConnection Delegate

- (void)resetAllPropertyValues
{
	// Some properties are purposely excluded from this method
	// because their state must be kept or they are reset elsewhere

	[self.batchMessages dequeueEntries];

	self.heldBatchLineCount = 0;

	[self removeLabeledRequests];

	[self removeOutgoingMessages];

	self.invokingISONCommandForFirstTime = NO;

	self.isAutojoining = NO;
	self.isAutojoined = NO;

	self.autojoinDelayedWarningCount = 0;

	self.isConnected = NO;
	self.isConnecting = NO;
	self.isLoggedIn = NO;
	self.isQuitting = NO;
	self.isDisconnecting = NO;

	self.inWhoisResponse = NO;
	self.inWhowasResponse = NO;

	self.isWaitingForNickServ = NO;
	self.serverHasNickServ = NO;
	self.userIsIdentifiedWithNickServ = NO;
	self.isAuthenticatedWithSASL = NO;
	self.nickServVerificationWarningShown = NO;
	self.messageActionsNoteShown = NO;

	self.CTCPReplyCount = 0;
	self.CTCPReplyCountStarted = 0;
	self.CTCPReplyCountBySender = nil;

	self.secretMessageTargets = nil;
	self.silentEchoes = nil;

	self.chatHistoryTargetsRemaining = 0;
	self.chatHistoryMissedConversationsRequested = NO;
	self.channelLimitNoted = NO;
	self.newQueryLimitPeriodStart = 0;
	self.newQueryCountInLimitPeriod = 0;
	self.newQueryLimitNoted = NO;

	self.userIsAway = NO;
	self.awayRestoredBeforeRegistration = NO;
	self.serverClockOffset = 0;
	self.userIsIRCop = NO;

	self.isConnectedToZNC = NO;
	self.zncBouncerIsSendingCertificateInfo = NO;
	self.zncBouncerCertificateChainDataMutable = nil;

	self.reconnectEnabled = NO;

	self.timeoutWarningShownToUser = NO;

	self.lastWhoRequestChannelListIndex = 0;

	self.server = nil;

	self.userHostmask = nil;
	self.userNickname = nil;

	self.tryingNicknameNumber = 0;
	self.tryingNicknameSentNickname = nil;

	self.nicknameRegainStopped = NO;
	self.nicknameRegainMonitored = nil;
	self.nicknameRegainAskedByIson = NO;
	self.nicknameRegainLastAttempt = nil;

	self.preAwayUserNickname = nil;

	self.lastMessageReceived = 0;

	[self resetCapabilities];

	[self.knownUsers removeAllUsers];
}

- (void)changeStateOffWithError:(nullable NSError *)disconnectError
{
	if (self.isConnecting == NO && self.isConnected == NO) {
		return;
	}

	BOOL isTerminating = self.isTerminating;

	/* The socket no longer says it was secured by now; its configuration does */
	if (self.isLoggedIn && self.socket.config.connectionPrefersSecuredConnection && self.connectionStartedAt) {
		[[IRCStrictTransportSecurity sharedPolicies] rescheduleExpiryForHost:self.socket.config.serverAddress sessionStartedAt:self.connectionStartedAt];
	}

	BOOL certificateRefusedByUser = self.socket.certificateRefusedByUser;

	self.socket = nil;

	[self removeTimedCommands];

	[self removeRequestedCommands];

	[self stopAutojoinTimer];
	[self stopAutojoinNextJoinTimer];
	[self stopAutojoinDelayedWarningTimer];
	[self stopISONTimer];
	[self stopPongTimer];
	[self stopRetryTimer];

	[self cancelPerformRequests];

	/* A list that was loading won't finish: Refresh works again */
	TDCServerChannelListDialog *channelListDialog = [self channelListDialog];

	if (channelListDialog && channelListDialog.contentAlreadyReceived == NO) {
		channelListDialog.contentAlreadyReceived = YES;
	}

	if (isTerminating == NO && self.reconnectEnabled && certificateRefusedByUser == NO) {
		[self startReconnectTimer];
	}

	[self.supportInfo reset];

	if (isTerminating == NO) {
		[TVCMainWindow updateUploadButton];
	}

	[self clearAddressBookCache];

	[self clearTrackedUsers];

	/* The server forgets its MONITOR list with the connection */
	self.monitoredQueryNicknames = nil;

	[self.chatHistoryPendingTargets removeAllObjects];

	[self chatHistoryNoteConnectionEnded];

	if (isTerminating == NO) {
		/* Lines still queued for the console (it may be loading) are kept: they
		 were received, and a connection that ends within moments of starting
		 (an STS upgrade, a server that closes right away) would lose them */
		IRCClientDisconnectMode disconnectType = self.disconnectType;

		if (disconnectError) {
			// TODO: Don't hardcode the error domain and code
			if ( disconnectError.code == IRCConnectionErrorCodeBadCertificate &&
				[disconnectError.domain isEqualToString:IRCConnectionErrorDomain])
			{
				disconnectType = IRCClientDisconnectModeBadCertificate;
			}

			[self printError:disconnectError.localizedDescription asCommand:TVCLogLineDefaultCommandValue];
		}

		NSString *disconnectMessage = nil;

		switch (disconnectType) {
			case IRCClientDisconnectModeNormal:
			{
				disconnectMessage = TXTLS(@"IRC[9b4-10]");

				break;
			}
			case IRCClientDisconnectModeComputerSleep:
			{
				disconnectMessage = TXTLS(@"IRC[drg-b7]");

				break;
			}
			case IRCClientDisconnectModeBadCertificate:
			{
				disconnectMessage = TXTLS(@"IRC[zro-bg]");

				break;
			}
			case IRCClientDisconnectModeServerRedirect:
			{
				disconnectMessage = TXTLS(@"IRC[wcl-po]");

				break;
			}
			case IRCClientDisconnectModeReachabilityChange:
			{
				disconnectMessage = TXTLS(@"IRC[isx-fi]");

				break;
			}
		} // switch()

		for (IRCChannel *channel in self.channelList) {
			if (channel.isActive == NO) {
				channel.errorOnLastJoinAttempt = NO;
			} else {
				[channel deactivate];

				if (channel.isUtility) {
					continue;
				}

				[self printDebugInformation:disconnectMessage inChannel:channel asCommand:TVCLogLineDisconnectCommandValue];
			}
		}

		[self printDebugInformationToConsole:disconnectMessage];

		[self.viewController mark];

		if (self.isConnected) {
			[self notifyEvent:TXNotificationTypeDisconnect lineType:TVCLogLineTypeDebug];
		}

		[self postEventToViewController:@"serverDisconnected"];
	}

	[self endLoggingSessions];

	[self resetAllPropertyValues];

	if (isTerminating == NO) {
		[mainWindow() reloadTreeGroup:self];

		[TVCMainWindow updateTitleFor:self];

		/* No replies without a connection */
		[self updateMessageActionsInViews];
	}
}

- (void)ircConnection:(IRCConnection *)sender willConnectToProxy:(NSString *)proxyHost port:(uint16_t)proxyPort
{
	NSParameterAssert(sender == self.socket);

	IRCConnectionProxyType proxyType = self.socket.config.proxyType;

	if (proxyType == IRCConnectionProxyTypeHTTP || proxyType == IRCConnectionProxyTypeHTTPS) {
		[self printDebugInformationToConsole:TXTLS(@"IRC[oby-av]", proxyHost, proxyPort)];
	} else {
		[self printDebugInformationToConsole:TXTLS(@"IRC[ni5-cy]", proxyHost, proxyPort)];
	}
}

- (void)ircConnectionDidSecureConnection:(IRCConnection *)sender withProtocolType:(tls_protocol_version_t)protocolType cipherSuite:(tls_ciphersuite_t)cipherSuite
{
	NSParameterAssert(sender == self.socket);

	NSString *protocolDescription = [RCMSecureTransport descriptionForProtocolType:protocolType];

	NSString *cipherDescription = [RCMSecureTransport descriptionForCipherSuite:cipherSuite];

	if (protocolDescription == nil || cipherDescription == nil) {
		return;
	}

	NSString *description = nil;

	if ([RCMSecureTransport isCipherSuiteDeprecated:cipherSuite] == NO) {
		description = TXTLS(@"IRC[uyz-4r]", protocolDescription, cipherDescription);
	} else {
		description = TXTLS(@"IRC[xwj-xy]", protocolDescription, cipherDescription);
	}

	[self printDebugInformationToConsole:TXTLS(@"IRC[ex4-f8]", description)];
}

- (void)ircConnectionDidConnect:(IRCConnection *)sender
{
	NSParameterAssert(sender == self.socket);

	if (self.isTerminating) {
		return;
	}

	[self startRetryTimer];

	/* If the address we are connecting to is not an IP address,
	 then we report back the actual IP address it was resolved to. */
	NSString *connectedAddress = self.socket.connectedAddress;

	if (connectedAddress == nil || self.socket.config.serverAddress.IPAddress) {
		[self printDebugInformationToConsole:TXTLS(@"IRC[4vt-ow]")];
	} else {
		[self printDebugInformationToConsole:TXTLS(@"IRC[l21-p7]", connectedAddress)];
	}

	self.isConnecting = NO;
	self.isConnected = YES;

	self.userNickname = self.config.nickname;

	self.tryingNicknameSentNickname = self.config.nickname;

	[TVCMainWindow updateTitleFor:self];

	[RZNotificationCenter() postNotificationName:IRCClientDidConnectNotification object:self];

	NSString *username = self.config.username;
	NSString *realName = self.config.realName;

	NSString *modeSymbols = @"0";

	NSString *serverPassword = self.server.serverPassword;

	if (self.config.setInvisibleModeOnConnect) {
		modeSymbols = @"8";
	}

	if (username.length == 0) {
		username = self.config.nickname;
	}

	if (realName.length == 0) {
		realName = self.config.nickname;
	}

	[self sendCapability:@"LS" data:@"302"];

	if (serverPassword) {
		[self sendPassword:serverPassword];
	}

	[self changeNickname:self.tryingNicknameSentNickname];

	[self send:@"USER", username, modeSymbols, @"*", realName, nil];
}

- (void)ircConnection:(IRCConnection *)sender didDisconnectWithError:(nullable NSError *)disconnectError
{
	NSParameterAssert(sender == self.socket);

//	if (self.isTerminating) {
//		return;
//	}

	[self changeStateOffWithError:disconnectError];

	/* Termination has its own slot: reconnect paths (retry, /CONN,
	 redirects, flood errors, irssi proxy) set disconnectCallback and must
	 not replace what quitting the app waits for */
	dispatch_block_t callback = (self.terminationCallback ?: self.disconnectCallback);

	self.terminationCallback = nil;
	self.disconnectCallback = nil;

	if (callback) {
		callback();
	}

	[RZNotificationCenter() postNotificationName:IRCClientDidDisconnectNotification object:self];
}

- (void)ircConnectionDidCloseReadStream:(IRCConnection *)sender
{
	NSParameterAssert(sender == self.socket);

	if (self.isTerminating) {
		return;
	}

	if (self.isDisconnecting) {
		return;
	}

	if (self.isQuitting) {
		[self disconnect];

		return;
	}

	[self printDebugInformationToConsole:TXTLS(@"IRC[5h5-sl]")];
}

/* Called on the main queue, one line at a time, in order: parsing depends
 on state the previous lines changed (capabilities, batches, ISUPPORT) */
- (void)ircConnection:(IRCConnection *)sender didReceiveData:(NSString *)data
{
	NSParameterAssert(sender == self.socket);

	if (self.isConnected == NO || self.isTerminating) {
		return;
	}

	if (data.length == 0) {
		return;
	}

	self.lastMessageReceived = [NSDate timeIntervalSince1970];

	worldController().bandwidthIn += data.length;

	worldController().messagesReceived += 1;

	[self rawDataLogIncomingTraffic:data];

	IRCMessage *message = [[IRCMessage alloc] initWithLine:data onClient:self];

	if (message == nil) {
		return;
	}

	message = [THOPluginDispatcher interceptServerInput:message for:self];

	if (message == nil) {
		return;
	}

	if ([self filterBatchCommandIncomingData:message]) {
		return;
	}

	[self processIncomingMessage:message];
}

- (void)processIncomingMessageAttributes:(IRCMessage *)message
{
	NSParameterAssert(message != nil);

	if (self.isLoggedIn == NO) {
		return;
	}

	if (message.isHistoric == NO) {
		return;
	}

	NSTimeInterval receivedTime = message.receivedAt.timeIntervalSince1970;

	if (receivedTime <= self.lastMessageServerTime) {
		return;
	}

	self.lastMessageServerTime = receivedTime;

	/* If the playback module is in use, then all messages are
	 set as historic, so we set any lines above our current 
	 reference date as not historic to avoid collisions. */
	if ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityPlayback]) {
		[message markAsNotHistoric];
	}
}

- (void)processIncomingMessage:(IRCMessage *)message
{
	NSParameterAssert(message != nil);

	XRPerformBlockSynchronouslyOnMainQueue(^{
		/* An answer to a labeled command goes to the window it was typed in */
		IRCClientLabeledRequest *previousRequest = self.labeledReplyRequest;

		self.labeledReplyRequest = [self labeledRequestForMessage:message];

		[self _processIncomingMessage:message];

		[self labeledMessageProcessed:message];

		self.labeledReplyRequest = previousRequest;
	});
}

- (void)_processIncomingMessage:(IRCMessage *)message
{
	NSParameterAssert(message != nil);

	/* Events in history (draft/event-playback) are printed, not applied */
	if ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityEventPlayback] && [self isChatHistoryMessage:message]) {
		IRCMessage *event = [self chatHistoryEventMessage:message];

		if (event == nil) {
			return;
		}

		message = event;
	}

	[self processIncomingMessageAttributes:message];

	[self noteServerClockOfMessage:message];

	[self processAccountTagInMessage:message];

	[self processBotTagInMessage:message];

	if (message.commandNumeric > 0) {
		[self receiveNumericReply:message];
	} else {
		NSUInteger commandNumeric = [IRCCommandIndex indexOfRemoteCommand:message.command];

		switch (commandNumeric) {
			case IRCRemoteCommandNotice: // Command: NOTICE
			case IRCRemoteCommandPrivmsg: // Command: PRIVMSG
			{
				[self receivePrivmsgAndNotice:message];

				break;
			}
			case IRCRemoteCommandError: // Command: ERROR
			{
				[self receiveError:message];

				break;
			}
			case IRCRemoteCommandInvite: // Command: INVITE
			{
				[self receiveInvite:message];

				break;
			}
			case IRCRemoteCommandJoin: // Command: JOIN
			{
				[self receiveJoin:message];

				break;
			}
			case IRCRemoteCommandKick: // Command: KICK
			{
				[self receiveKick:message];

				break;
			}
			case IRCRemoteCommandKill: // Command: KILL
			{
				[self receiveKill:message];

				break;
			}
			case IRCRemoteCommandMode: // Command: MODE
			{
				[self receiveMode:message];

				break;
			}
			case IRCRemoteCommandNick: // Command: NICK
			{
				[self receiveNick:message];

				break;
			}
			case IRCRemoteCommandPart: // Command: PART
			{
				[self receivePart:message];

				break;
			}
			case IRCRemoteCommandPing: // Command: PING
			{
				[self receivePing:message];

				break;
			}
			case IRCRemoteCommandQuit: // Command: QUIT
			{
				[self receiveQuit:message];

				break;
			}
			case IRCRemoteCommandTopic: // Command: TOPIC
			{
				[self receiveTopic:message];

				break;
			}
			case IRCRemoteCommandWallops: // Command: WALLOPS
			{
				[self receiveWallops:message];

				break;
			}
			case IRCRemoteCommandAuthenticate: // Command: AUTHENTICATE
			case IRCRemoteCommandCap: // Command: CAP
			{
				[self updateConnectedToZNCPropertyWithMessage:message];

				[self receiveCapabilityOrAuthenticationRequest:message];

				break;
			}
			case IRCRemoteCommandAway: // Command: AWAY (away-notify CAP)
			{
				[self receiveAwayNotifyCapability:message];

				break;
			}
			case IRCRemoteCommandBatch: // BATCH
			{
				[self receiveBatch:message];

				break;
			}
			case IRCRemoteCommandCertinfo: // CERTINFO
			{
				[self receiveCertInfo:message];

				break;
			}
			case IRCRemoteCommandChghost:
			{
				[self receiveChangeHost:message];

				break;
			}
			case IRCRemoteCommandAccount: // Command: ACCOUNT (account-notify CAP)
			{
				[self receiveAccount:message];

				break;
			}
			case IRCRemoteCommandSetname: // Command: SETNAME (setname CAP)
			{
				[self receiveSetName:message];

				break;
			}
			case IRCRemoteCommandTagmsg: // Command: TAGMSG (reactions, typing notifications)
			{
				/* Someone ignored can't react to messages or show as typing */
				if ([self tagmsgIsFromIgnoredSender:message]) {
					break;
				}

				if ([self receiveReactionTagmsg:message]) {
					break;
				}

				[self receiveTagmsg:message];

				break;
			}
			case IRCRemoteCommandMarkread: // Command: MARKREAD (draft/read-marker)
			{
				[self receiveMarkRead:message];

				break;
			}
			case IRCRemoteCommandChathistory: // Command: CHATHISTORY (draft/chathistory TARGETS)
			{
				[self receiveChatHistory:message];

				break;
			}
			case IRCRemoteCommandRegister: // Command: REGISTER (draft/account-registration)
			case IRCRemoteCommandVerify: // Command: VERIFY
			{
				[self receiveAccountRegistrationReply:message];

				break;
			}
			case IRCRemoteCommandRedact: // Command: REDACT (draft/message-redaction)
			{
				[self receiveRedact:message];

				break;
			}
			case IRCRemoteCommandBouncer: // Command: BOUNCER (soju.im/bouncer-networks)
			{
				[self receiveBouncer:message];

				break;
			}
			case IRCRemoteCommandFail: // Commands: FAIL, WARN, NOTE (standard-replies)
			case IRCRemoteCommandWarn:
			case IRCRemoteCommandNote:
			{
				[self receiveStandardReply:message];

				break;
			}
		} // switch
	}

	[self processBundlesServerMessage:message];
}

- (void)ircConnection:(IRCConnection *)sender willSendData:(NSString *)data
{
	NSParameterAssert(sender == self.socket);

	if (self.isTerminating) {
		return;
	}

	[self rawDataLogOutgoingTraffic:data];

	[self noteLineWritten:data];
}

@end

NS_ASSUME_NONNULL_END
