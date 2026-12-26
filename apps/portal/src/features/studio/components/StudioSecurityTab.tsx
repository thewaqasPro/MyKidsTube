import React from 'react';
import { CircleUserRound } from 'lucide-react';
import { SecurityPasskeysCard } from './SecurityPasskeysCard';
import { SecurityPinGateCard } from './SecurityPinGateCard';
import { SecuritySessionsCard } from './SecuritySessionsCard';
import { AccountCard } from './AccountCard';
import { PageHeader, Row, Section, buttonClass } from './ui';

export interface StudioSecurityTabProps {
  currentUser?: {
    id: string;
    name?: string;
    email?: string;
    role?: string;
  } | null;
  onSignOut: () => void;
  passkeysList: any[];
  loadingPasskeys: boolean;
  isAddingPasskeyOpen: boolean;
  onToggleAddingPasskeyOpen: () => void;
  newPasskeyName: string;
  onNewPasskeyNameChange: (val: string) => void;
  registeringPasskey: boolean;
  onRegisterPasskey: (e: React.FormEvent) => void;
  onDeletePasskey: (id: string, name: string) => void;
  onRefreshPasskeys: () => void;
  passkeyNotice: { message: string; type: 'success' | 'error' } | null;
  onDismissPasskeyNotice: () => void;
  pinStatus: { hasCustomPin: boolean } | null;
  newPin: string;
  onNewPinChange: (val: string) => void;
  confirmPin: string;
  onConfirmPinChange: (val: string) => void;
  showPin: boolean;
  onToggleShowPin: () => void;
  isUpdatingPin: boolean;
  onUpdatePin: (e: React.FormEvent) => void;
  pinNotice: { message: string; type: 'success' | 'error' } | null;
  onDismissPinNotice: () => void;
  sessionsList: any[];
  loadingSessions: boolean;
  onRefreshSessions: () => void;
  onRevokeSession: (token: string) => void;
  onRevokeOtherSessions: () => void;
  revokingSessionId: string | null;
}

export const StudioSecurityTab: React.FC<StudioSecurityTabProps> = ({
  currentUser,
  onSignOut,
  passkeysList,
  loadingPasskeys,
  isAddingPasskeyOpen,
  onToggleAddingPasskeyOpen,
  newPasskeyName,
  onNewPasskeyNameChange,
  registeringPasskey,
  onRegisterPasskey,
  onDeletePasskey,
  onRefreshPasskeys,
  passkeyNotice,
  onDismissPasskeyNotice,
  pinStatus,
  newPin,
  onNewPinChange,
  confirmPin,
  onConfirmPinChange,
  showPin,
  onToggleShowPin,
  isUpdatingPin,
  onUpdatePin,
  pinNotice,
  onDismissPinNotice,
  sessionsList,
  loadingSessions,
  onRefreshSessions,
  onRevokeSession,
  onRevokeOtherSessions,
  revokingSessionId,
}) => {
  const isPinOnly = currentUser?.id === 'legacy_parent';
  return (
    <div className="space-y-6 max-w-3xl">
      <PageHeader title="Settings" />

      <Section title="Parent account">
        <Row
          icon={<CircleUserRound />}
          title={currentUser?.name || 'Parent'}
          hint={isPinOnly ? 'Opened with the Studio PIN' : currentUser?.email}
        >
          <button onClick={onSignOut} className={buttonClass}>
            Sign out
          </button>
        </Row>
        {isPinOnly && (
          <Row title="Use a full account" hint="Sign in with email and password to use Face ID or Touch ID" href="/login" />
        )}
      </Section>

      <SecurityPasskeysCard
        passkeysList={passkeysList}
        loadingPasskeys={loadingPasskeys}
        isAddingPasskeyOpen={isAddingPasskeyOpen}
        onToggleAddingPasskeyOpen={onToggleAddingPasskeyOpen}
        newPasskeyName={newPasskeyName}
        onNewPasskeyNameChange={onNewPasskeyNameChange}
        registeringPasskey={registeringPasskey}
        onRegisterPasskey={onRegisterPasskey}
        onDeletePasskey={onDeletePasskey}
        onRefreshPasskeys={onRefreshPasskeys}
        passkeyNotice={passkeyNotice}
        onDismissPasskeyNotice={onDismissPasskeyNotice}
      />

      <SecurityPinGateCard
        pinStatus={pinStatus}
        newPin={newPin}
        onNewPinChange={onNewPinChange}
        confirmPin={confirmPin}
        onConfirmPinChange={onConfirmPinChange}
        showPin={showPin}
        onToggleShowPin={onToggleShowPin}
        isUpdatingPin={isUpdatingPin}
        onUpdatePin={onUpdatePin}
        pinNotice={pinNotice}
        onDismissPinNotice={onDismissPinNotice}
      />

      <SecuritySessionsCard
        sessionsList={sessionsList}
        loadingSessions={loadingSessions}
        onRefreshSessions={onRefreshSessions}
        onRevokeSession={onRevokeSession}
        onRevokeOtherSessions={onRevokeOtherSessions}
        revokingSessionId={revokingSessionId}
      />

      {currentUser && !isPinOnly && <AccountCard />}
    </div>
  );
};
