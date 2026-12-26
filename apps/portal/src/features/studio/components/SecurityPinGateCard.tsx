import React from 'react';
import {
  KeyRound,
  RefreshCw,
  Check,
  CheckCircle,
  AlertCircle,
  X,
} from 'lucide-react';

interface SecurityPinGateCardProps {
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
}

export const SecurityPinGateCard: React.FC<SecurityPinGateCardProps> = ({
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
}) => {
  return (
    <div className="p-6 bg-surface border border-border rounded-2xl space-y-5">
      <div className="flex items-start justify-between">
        <div className="flex items-center gap-3">
          <div className="text-text-secondary">
            <KeyRound className="w-5 h-5" />
          </div>
          <div>
            <h3 className="text-[14px] font-semibold text-white">Studio PIN</h3>
            <p className="text-[12px] text-text-muted">
              4 to 6 digits, for opening this Studio without a password. Each phone keeps its own app PIN.
            </p>
          </div>
        </div>
        <span
          className={`px-2.5 py-1 rounded-full text-[11px] font-medium border ${
            pinStatus?.hasCustomPin
              ? 'bg-emerald-500/10 text-emerald-400 border-emerald-500/20'
              : 'bg-amber-500/10 text-amber-400 border-amber-500/20'
          }`}
        >
          {pinStatus?.hasCustomPin ? 'Set' : 'Default (1234)'}
        </span>
      </div>

      {pinStatus && !pinStatus.hasCustomPin && (
        <div className="p-3 rounded-xl text-[12px] flex items-center gap-2 bg-amber-500/10 border border-amber-500/20 text-amber-200">
          <AlertCircle className="w-4 h-4 shrink-0" />
          <span>Anyone can open this Studio with the default PIN. Choose your own now.</span>
        </div>
      )}

      <form onSubmit={onUpdatePin} className="p-4 bg-canvas-deep border border-border rounded-xl space-y-4 max-w-lg">
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label className="block text-[11px] font-semibold text-text-secondary mb-1.5">
              New PIN (4–6 Digits)
            </label>
            <div className="relative">
              <input
                type={showPin ? 'text' : 'password'}
                value={newPin}
                onChange={(e) => onNewPinChange(e.target.value.replace(/\D/g, '').slice(0, 6))}
                placeholder="••••"
                maxLength={6}
                className="w-full px-3.5 py-2.5 bg-surface border border-border rounded-xl text-white font-mono text-[16px] tracking-widest focus:outline-none focus:border-sky"
              />
            </div>
          </div>
          <div>
            <label className="block text-[11px] font-semibold text-text-secondary mb-1.5">
              Confirm New PIN
            </label>
            <div className="relative">
              <input
                type={showPin ? 'text' : 'password'}
                value={confirmPin}
                onChange={(e) => onConfirmPinChange(e.target.value.replace(/\D/g, '').slice(0, 6))}
                placeholder="••••"
                maxLength={6}
                className="w-full px-3.5 py-2.5 bg-surface border border-border rounded-xl text-white font-mono text-[16px] tracking-widest focus:outline-none focus:border-sky"
              />
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
          <button
            type="button"
            onClick={onToggleShowPin}
            className="text-[11px] text-text-muted hover:text-white transition-colors cursor-pointer"
          >
            {showPin ? 'Hide PIN numbers' : 'Show PIN numbers'}
          </button>

          <button
            type="submit"
            disabled={isUpdatingPin || newPin.length < 4 || newPin !== confirmPin}
            className="flex items-center gap-2 px-4 py-2 bg-coral hover:bg-coral-hover disabled:opacity-50 text-white text-[12px] font-semibold rounded-xl transition-all cursor-pointer"
          >
            {isUpdatingPin ? (
              <>
                <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                Saving...
              </>
            ) : (
              <>
                <Check className="w-3.5 h-3.5" />
                Save PIN
              </>
            )}
          </button>
        </div>
      </form>

      {pinNotice && (
        <div
          className={`p-3 rounded-xl text-[12px] flex flex-wrap items-center justify-between gap-2 ${
            pinNotice.type === 'success'
              ? 'bg-emerald-500/10 border border-emerald-500/20 text-emerald-300'
              : 'bg-red-500/10 border border-red-500/20 text-red-300'
          }`}
        >
          <div className="flex items-center gap-2">
            {pinNotice.type === 'success' ? (
              <CheckCircle className="w-4 h-4 shrink-0" />
            ) : (
              <AlertCircle className="w-4 h-4 shrink-0" />
            )}
            <span>{pinNotice.message}</span>
          </div>
          <button onClick={onDismissPinNotice} className="text-white/60 hover:text-white">
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      )}
    </div>
  );
};
