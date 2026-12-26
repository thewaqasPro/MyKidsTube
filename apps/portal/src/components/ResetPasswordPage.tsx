import React, { useState } from 'react';
import { authClient } from '@/lib/auth-client';

export const ResetPasswordPage: React.FC<{ token: string | null }> = ({ token }) => {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  const [error, setError] = useState('');

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!token) return;
    setBusy(true);
    setError('');
    try {
      const res = await authClient.resetPassword({ newPassword: password, token });
      if (res.error) throw new Error(res.error.message);
      setDone(true);
    } catch (err: any) {
      setError(err.message || 'Could not reset the password.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="min-h-screen flex items-center justify-center p-4">
      <div className="w-full max-w-md bg-surface border-2 border-border rounded-[32px] p-8 space-y-4">
        <h1 className="text-2xl font-display font-black text-white">Choose a new password</h1>
        {done ? (
          <p className="text-sm text-text-secondary">
            Your password was changed. Sign in again in the app, or{' '}
            <a href="/login" className="text-sky font-bold">
              open the Studio
            </a>
            .
          </p>
        ) : !token ? (
          <p className="text-sm text-text-secondary">
            This link has expired or was already used. Ask for a new one from the sign-in page.
          </p>
        ) : (
          <form onSubmit={submit} className="space-y-3">
            <input
              type="password"
              autoComplete="new-password"
              aria-label="New password"
              placeholder="At least 8 characters"
              minLength={8}
              required
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="w-full bg-canvas-deep border-2 border-border focus:border-sky rounded-xl px-4 py-3 text-white text-sm outline-none"
            />
            {error && <p role="alert" className="text-sm text-red-300">{error}</p>}
            <button
              type="submit"
              disabled={busy}
              className="w-full py-3.5 bg-coral hover:bg-coral-hover disabled:opacity-40 text-white font-bold text-sm rounded-2xl cursor-pointer"
            >
              Save new password
            </button>
          </form>
        )}
      </div>
    </main>
  );
};
