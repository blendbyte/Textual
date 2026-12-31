/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2026 Blendbyte GmbH & respective contributors.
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

#import "NSStringHelper.h"
#import "IRCBouncerAccountPrivate.h"
#import "IRCClientConfigPrivate.h"
#import "IRCMessagePrivate.h"
#import "IRCMessageBatchPrivate.h"
#import "IRCClientInternal.h"
#import "IRCWorldPrivate.h"
#import "TXMasterControllerPrivate.h"

NS_ASSUME_NONNULL_BEGIN

NSNotificationName const IRCClientBouncerNetworksChangedNotification = @"IRCClientBouncerNetworksChangedNotification";

@implementation IRCClient (Bouncer)

/* soju.im/bouncer-networks: a server linked to a soju account logs in to
 the account with SASL and is bound to its network (BOUNCER BIND) before
 registration ends; the bouncer's networks are kept in bouncerNetworks
 (all of them when a list arrives, then each change soju reports).
 ZNC has no such interface: its networks come from ListNetworks to *status,
 a table read by its layout (IRCZNCNetworkListReader) and kept out of view. */

- (BOOL)isLinkedToSojuAccount
{
	return (self.bouncerAccount.kind == IRCBouncerKindSoju);
}

- (BOOL)shouldRequestBouncerCapability:(ClientIRCv3SupportedCapability)capability
{
	/* Asked only for linked servers: on a connection that isn't bound,
	 soju then stops showing every network's channels in one */
	IRCBouncerAccount *account = self.bouncerAccount;

	if (account.kind != IRCBouncerKindSoju) {
		return NO;
	}

	if (capability == ClientIRCv3SupportedCapabilityBouncerNetworksNotify) {
		return account.checksForNetworkChanges;
	}

	return YES;
}

/* The bouncer's login only until it succeeded: once bound, soju offers
 the network's SASL (CAP NEW, even before registration ends) and passes
 it on, so that one is the network's own account, from the server's settings */
- (BOOL)usesBouncerLogin
{
	return (self.isLoggedIn == NO && self.isAuthenticatedWithSASL == NO && self.isLinkedToSojuAccount);
}

- (nullable NSString *)bouncerSASLUsername
{
	if (self.usesBouncerLogin == NO) {
		return nil;
	}

	return self.bouncerAccount.username;
}

- (nullable NSString *)bouncerSASLPassword
{
	if (self.usesBouncerLogin == NO) {
		return nil;
	}

	return self.bouncerAccount.password;
}

- (void)bindBouncerNetworkBeforeRegistration
{
	if ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityBouncerNetworks] == NO) {
		return;
	}

	NSString *networkIdentifier = self.config.bouncerNetwork;

	if (networkIdentifier.length == 0 || self.isLinkedToSojuAccount == NO) {
		return;
	}

	[self send:@"BOUNCER", @"BIND", networkIdentifier, nil];
}

- (BOOL)canRequestBouncerNetworks
{
	if (self.isLoggedIn == NO) {
		return NO;
	}

	return ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityBouncerNetworks] ||
			(self.isConnectedToZNC && self.bouncerAccount.kind == IRCBouncerKindZNC));
}

- (void)requestBouncerNetworksThen:(nullable void (^)(void))completion
{
	if (self.canRequestBouncerNetworks == NO) {
		return;
	}

	self.bouncerNetworksRequestCompletion = completion;

	if ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityBouncerNetworks]) {
		[self send:@"BOUNCER", @"LISTNETWORKS", nil];

		return;
	}

	/* Asked already: that answer completes this request too. A second one
	 would be shown, as reading ends with the first. */
	if (self.zncNetworkListReader) {
		return;
	}

	self.zncNetworkListReader = [IRCZNCNetworkListReader new];

	[self sendCommand:@"ListNetworks" toZNCModuleNamed:@"status"];
}

/* soju sends its list unasked (-notify); ZNC is asked once registered */
- (void)requestBouncerNetworksAfterRegistration
{
	IRCBouncerAccount *account = self.bouncerAccount;

	if (account.kind != IRCBouncerKindZNC || account.checksForNetworkChanges == NO) {
		return;
	}

	/* One list for the bouncer: through the first of its servers that connects */
	if ([worldController() networkListOfBouncerAccount:account]) {
		return;
	}

	for (IRCClient *client in [worldController() clientsOfBouncerAccount:account]) {
		if (client.zncNetworkListReader) {
			return;
		}
	}

	[self requestBouncerNetworksThen:nil];
}

/* A line of the answer to our ListNetworks: read, not shown, however late it
 comes (ZNC sends the playback asked for before it first) */
- (BOOL)receiveZNCNetworkListLine:(IRCMessage *)m
{
	NSParameterAssert(m != nil);

	IRCZNCNetworkListReader *reader = self.zncNetworkListReader;

	if (reader == nil) {
		return NO;
	}

	if ([m.command isEqualToString:@"PRIVMSG"] == NO || m.paramsCount < 2 || [self nickname:m.senderNickname isZNCUser:@"status"] == NO) {
		return NO;
	}

	/* Attached to a network, so the list can't be empty: a line before the
	 table is ordinary *status chat, not "no networks" */
	if ([reader lineBelongsToTable:[m paramAt:1]] == NO) {
		return NO;
	}

	if ([reader readLine:[m paramAt:1]] == NO) {
		return NO;
	}

	if (reader.finished) {
		self.zncNetworkListReader = nil;

		[self receiveBouncerNetworkList:reader.networkList];
	}

	return YES;
}

- (nullable IRCBouncerNetworkList *)bouncerNetworks
{
	return self.bouncerNetworksReceived;
}

- (void)resetBouncerNetworks
{
	BOOL hadNetworks = (self.bouncerNetworksReceived != nil);

	self.bouncerNetworksReceived = nil;
	self.bouncerNetworksBatchList = nil;

	self.zncNetworkListReader = nil;

	self.bouncerNetworksRequestCompletion = nil;

	/* Its notices went with the list */
	IRCBouncerAccount *account = self.bouncerAccount;

	if (hadNetworks && account) {
		[worldController() bouncerNetworksOfAccountChanged:account];
	}
}

/* BOUNCER NETWORK <netid> <attributes>; the other replies (BIND and the
 ADDNETWORK family) carry nothing to keep */
- (void)receiveBouncer:(IRCMessage *)m
{
	NSParameterAssert(m != nil);

	if (m.paramsCount < 3 || [[m paramAt:0] isEqualToStringIgnoringCase:@"NETWORK"] == NO) {
		return;
	}

	/* Only a bouncer that offered its network list sends one */
	if ([self isCapabilityEnabled:ClientIRCv3SupportedCapabilityBouncerNetworks] == NO) {
		return;
	}

	NSString *networkIdentifier = [m paramAt:1];
	NSString *attributes = [m paramAt:2];

	/* Part of a whole list (a batch being processed) */
	IRCBouncerNetworkList *batchList = self.bouncerNetworksBatchList;

	if (batchList) {
		[batchList updateNetwork:networkIdentifier attributes:attributes];

		return;
	}

	IRCBouncerNetworkList *list = self.bouncerNetworksReceived;

	if (list == nil) {
		list = [IRCBouncerNetworkList new];

		self.bouncerNetworksReceived = list;
	}

	if ([list updateNetwork:networkIdentifier attributes:attributes] == IRCBouncerNetworkChangeNone) {
		return;
	}

	[self bouncerNetworksChanged];
}

/* A soju.im/bouncer-networks batch is the whole list: it replaces the one kept */
- (void)processBouncerNetworksBatchMessage:(IRCMessageBatchMessage *)batchMessage
{
	NSParameterAssert(batchMessage != nil);

	IRCBouncerNetworkList *list = [IRCBouncerNetworkList new];

	self.bouncerNetworksBatchList = list;

	[self recursivelyProcessBatchMessage:batchMessage];

	self.bouncerNetworksBatchList = nil;

	[self receiveBouncerNetworkList:list];
}

/* A whole list (soju's batch, ZNC's table): it replaces the one kept and
 completes a request waiting for it */
- (void)receiveBouncerNetworkList:(IRCBouncerNetworkList *)list
{
	NSParameterAssert(list != nil);

	self.bouncerNetworksReceived = list;

	[self bouncerNetworksChanged];

	void (^completion)(void) = self.bouncerNetworksRequestCompletion;

	self.bouncerNetworksRequestCompletion = nil;

	if (completion) {
		completion();
	}
}

- (void)bouncerNetworksChanged
{
	LogToConsoleInfo("Bouncer networks: %lu", (unsigned long)self.bouncerNetworksReceived.networks.count);

	IRCBouncerAccount *account = self.bouncerAccount;

	if (account) {
		[worldController() bouncerNetworksOfAccountChanged:account];
	}

	[RZNotificationCenter() postNotificationName:IRCClientBouncerNetworksChangedNotification object:self];
}

@end

NS_ASSUME_NONNULL_END
