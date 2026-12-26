import React, { useState } from 'react';
import { UserCog } from 'lucide-react';
import { authClient } from '@/lib/auth-client';

const inputClass =
  'w-full px-3.5 py-2.5 bg-surface border border-border rounded-xl text-white text-[13px] focus:outline-none focus:border-sky';

export const AccountCard: React.FC = () => {
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [deletePassword, setDeletePassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{ text: string; ok: boolean } | null>(null);

  const run = async (action: () => Promise<{ error?: { message?: string } | null }>, onSuccess: () => void) => {
    setBusy(true);
    setNotice(null);
    try {
      const { error } = await action();
      if (error) throw new Error(error.message);
      onSuccess();
    } catch (err: any) {
      setNotice({ text: err?.message || 'That did not work. Please try again.', ok: false });
    } finally {
      setBusy(false);
    }
  };

  const changePassword = (e: React.FormEvent) => {
    e.preventDefault();
    run(
      () => authClient.changePassword({ currentPassword, newPassword, revokeOtherSessions: true }),
      () => {
        setCurrentPassword('');
        setNewPassword('');
        setNotice({ text: 'Password changed. Other devices were signed out.', ok: true });
      }
    );
  };

  const deleteAccount = (e: React.FormEvent) => {
    e.preventDefault();
    if (!window.confirm('Delete your account, videos, child profiles and watch history? This cannot be undone.')) return;
    run(
      () => authClient.deleteUser({ password: deletePassword }),
      () => (window.location.href = '/login')
    );
  };

  return (
    <div className="p-6 bg-surface border border-border rounded-2xl space-y-5">
      <div className="flex items-center gap-3">
        <div className="p-2.5 rounded-xl bg-sky/10 text-sky border border-sky/20">
          <UserCog className="w-6 h-6" />
        </div>
        <h3 className="text-[16px] font-bold text-white">Account</h3>
      </div>

      {notice && (
        <div
          role="status"
          className={`p-3 rounded-xl text-[12px] border ${
            notice.ok
              ? 'bg-emerald-500/10 border-emerald-500/20 text-emerald-300'
              : 'bg-red-500/10 border-red-500/20 text-red-300'
          }`}
        >
          {notice.text}
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <form onSubmit={changePassword} className="p-4 bg-canvas-deep border border-border rounded-xl space-y-3">
          <h4 className="text-[13px] font-bold text-white">Change password</h4>
          <input
            type="password"
            autoComplete="current-password"
            aria-label="Current password"
            placeholder="Current password"
            value={currentPassword}
            onChange={(e) => setCurrentPassword(e.target.value)}
            className={inputClass}
            required
          />
          <input
            type="password"
            autoComplete="new-password"
            aria-label="New password"
            placeholder="New password (at least 8 characters)"
            minLength={8}
            value={newPassword}
            onChange={(e) => setNewPassword(e.target.value)}
            className={inputClass}
            required
          />
          <button
            type="submit"
            disabled={busy}
            className="px-4 py-2 bg-sky hover:bg-sky-hover disabled:opacity-50 text-white text-[12px] font-semibold rounded-xl cursor-pointer"
          >
            Change password
          </button>
        </form>

        <form onSubmit={deleteAccount} className="p-4 bg-canvas-deep border border-red-500/20 rounded-xl space-y-3">
          <h4 className="text-[13px] font-bold text-white">Delete account</h4>
          <p className="text-[12px] text-text-muted">
            Removes your videos, child profiles, watch history and paired devices for good.
          </p>
          <input
            type="password"
            autoComplete="current-password"
            aria-label="Password to confirm deletion"
            placeholder="Your password"
            value={deletePassword}
            onChange={(e) => setDeletePassword(e.target.value)}
            className={inputClass}
            required
          />
          <button
            type="submit"
            disabled={busy}
            className="px-4 py-2 bg-red-600/80 hover:bg-red-600 disabled:opacity-50 text-white text-[12px] font-semibold rounded-xl cursor-pointer"
          >
            Delete account
          </button>
        </form>
      </div>
    </div>
  );
};
