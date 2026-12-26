import React, { useEffect, useState } from 'react';
import { Sliders, PauseCircle, PlayCircle, UserPlus, CheckCircle, AlertCircle } from 'lucide-react';
import { BedtimeFields } from './BedtimeFields';
import { ChildRulesRow, LIMIT_OPTIONS } from './ChildRulesRow';

interface RemoteSettingsState {
  daily_limit_minutes: number;
  autoplay_enabled: boolean;
  skip_intro_long_videos: boolean;
  skip_intro_shorts: boolean;
  skip_intro_seconds: number;
  remote_paused: boolean;
  remote_lock_message: string;
  multi_profiles_enabled: boolean;
  player_sidebar_enabled: boolean;
  bedtime_start: string | null;
  bedtime_end: string | null;
}

export const RemoteFamilyControlsCard: React.FC = () => {
  const [settings, setSettings] = useState<RemoteSettingsState>({
    daily_limit_minutes: 60,
    autoplay_enabled: true,
    skip_intro_long_videos: true,
    skip_intro_shorts: false,
    skip_intro_seconds: 5,
    remote_paused: false,
    remote_lock_message: '',
    multi_profiles_enabled: false,
    player_sidebar_enabled: false,
    bedtime_start: null,
    bedtime_end: null,
  });
  const [profiles, setProfiles] = useState<any[]>([]);
  const [newProfileName, setNewProfileName] = useState('');
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);

  const loadData = async () => {
    setLoading(true);
    try {
      const [setRes, profRes] = await Promise.all([
        fetch('/api/v1/parent/settings'),
        fetch('/api/v1/parent/profiles'),
      ]);
      if (setRes.ok) {
        const sData = (await setRes.json()) as any;
        setSettings((prev) => ({ ...prev, ...sData }));
      }
      if (profRes.ok) {
        const pData = (await profRes.json()) as any;
        setProfiles(Array.isArray(pData.profiles) ? pData.profiles : []);
      }
    } catch {
      // Ignore transient load failures
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, []);

  const saveChildRules = async (id: string, rules: Record<string, unknown>) => {
    setSaving(true);
    setFailure(null);
    try {
      const res = await fetch('/api/v1/parent/profiles', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ id, ...rules }),
      });
      if (!res.ok) throw new Error();
      setProfiles((prev) => prev.map((p) => (p.id === id ? { ...p, ...rules } : p)));
    } catch {
      setFailure('Not saved. Check your connection and try again.');
    } finally {
      setSaving(false);
    }
  };

  const saveSettings = async (patch: Partial<RemoteSettingsState> & { reset_device_pins?: boolean }) => {
    const previous = settings;
    setSettings({ ...settings, ...patch });
    setSaving(true);
    setNotice(null);
    setFailure(null);
    try {
      const res = await fetch('/api/v1/parent/settings', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(patch),
      });
      if (res.ok) {
        const data = (await res.json()) as any;
        if (data.settings) setSettings(data.settings);
        setNotice(patch.reset_device_pins ? 'App PINs will be reset on kid devices' : 'Saved');
        setTimeout(() => setNotice(null), 3000);
      } else {
        throw new Error();
      }
    } catch {
      setSettings(previous);
      setFailure('Not saved. Check your connection and try again.');
    } finally {
      setSaving(false);
    }
  };

  const handleAddProfile = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newProfileName.trim()) return;
    setSaving(true);
    try {
      const res = await fetch('/api/v1/parent/profiles', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ name: newProfileName.trim(), avatar_icon: 'bear', age_bracket: 'all' }),
      });
      if (res.ok) {
        setNewProfileName('');
        await loadData();
        setNotice('Child profile created & synced!');
        setTimeout(() => setNotice(null), 3000);
      }
    } finally {
      setSaving(false);
    }
  };

  const handleDeleteProfile = async (id: string) => {
    setSaving(true);
    try {
      const res = await fetch(`/api/v1/parent/profiles?id=${encodeURIComponent(id)}`, {
        method: 'DELETE',
      });
      if (res.ok) {
        await loadData();
        setNotice('Profile removed.');
        setTimeout(() => setNotice(null), 3000);
      }
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="p-6 bg-surface border border-border rounded-2xl shadow-lg space-y-5">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="p-2.5 rounded-xl bg-amber-500/15 text-amber-400 border border-amber-500/30">
            <Sliders className="w-5 h-5" />
          </div>
          <div>
            <h3 className="text-[16px] font-bold text-white">Remote Kid Device Rules & Profiles</h3>
            <p className="text-[12px] text-text-secondary">
              Changes made here automatically sync to all paired kids&apos; phones and tablets.
            </p>
          </div>
        </div>
        {failure && (
          <div className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-red-500/15 border border-red-500/30 text-red-300 text-xs font-semibold">
            <AlertCircle className="w-3.5 h-3.5" />
            <span>{failure}</span>
          </div>
        )}
        {notice && (
          <div className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-emerald-500/15 border border-emerald-500/30 text-emerald-300 text-xs font-semibold">
            <CheckCircle className="w-3.5 h-3.5" />
            <span>{notice}</span>
          </div>
        )}
      </div>

      {loading ? (
        <div className="text-xs text-text-muted py-4">Loading family controls...</div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {/* Remote Pause Toggle */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white flex items-center gap-2">
                {settings.remote_paused ? (
                  <PauseCircle className="w-4 h-4 text-red-400" />
                ) : (
                  <PlayCircle className="w-4 h-4 text-emerald-400" />
                )}
                <span>{settings.remote_paused ? 'Kids Devices Paused' : 'Kids Devices Active'}</span>
              </div>
              <p className="text-xs text-text-muted mt-0.5">
                Instantly pause or resume all paired kid apps remotely.
              </p>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() => saveSettings({ remote_paused: !settings.remote_paused })}
              className={`px-3.5 py-2 rounded-xl text-xs font-bold transition-colors cursor-pointer ${
                settings.remote_paused
                  ? 'bg-emerald-600 hover:bg-emerald-500 text-white'
                  : 'bg-red-600/80 hover:bg-red-600 text-white'
              }`}
            >
              {settings.remote_paused ? 'Resume' : 'Pause All'}
            </button>
          </div>

          {/* Daily Screen Time Limit */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Daily Screen Time</div>
              <p className="text-xs text-text-muted mt-0.5">Total watching time per child, per day.</p>
            </div>
            <select
              value={settings.daily_limit_minutes}
              disabled={saving}
              onChange={(e) => saveSettings({ daily_limit_minutes: Number(e.target.value) })}
              className="bg-surface border border-border rounded-xl px-3 py-2 text-xs text-white font-semibold"
            >
              {(LIMIT_OPTIONS.includes(settings.daily_limit_minutes)
                ? LIMIT_OPTIONS
                : [...LIMIT_OPTIONS, settings.daily_limit_minutes]
              ).map((m) => (
                <option key={m} value={m}>
                  {m === 0 ? 'Unlimited' : `${m} min`}
                </option>
              ))}
            </select>
          </div>

          {/* Bedtime */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex flex-wrap items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Bedtime</div>
              <p className="text-xs text-text-muted mt-0.5">No videos between these times.</p>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              {settings.bedtime_start && (
                <BedtimeFields
                  start={settings.bedtime_start}
                  end={settings.bedtime_end}
                  disabled={saving}
                  onSave={(start, end) => saveSettings({ bedtime_start: start, bedtime_end: end })}
                />
              )}
              <button
                type="button"
                disabled={saving}
                onClick={() =>
                  saveSettings(
                    settings.bedtime_start
                      ? { bedtime_start: null, bedtime_end: null }
                      : { bedtime_start: '20:00', bedtime_end: '07:00' }
                  )
                }
                className={`px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer ${
                  settings.bedtime_start
                    ? 'bg-sky/20 text-sky border border-sky/40'
                    : 'bg-surface text-text-muted border border-border'
                }`}
              >
                {settings.bedtime_start ? 'On' : 'Off'}
              </button>
            </div>
          </div>

          {/* Forgotten app PIN */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Forgot the PIN on a kid device?</div>
              <p className="text-xs text-text-muted mt-0.5">Removes the app PIN on every paired kid device.</p>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() => {
                if (window.confirm('Remove the app PIN on all paired kid devices?')) saveSettings({ reset_device_pins: true });
              }}
              className="px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer bg-surface text-white border border-border"
            >
              Reset PINs
            </button>
          </div>

          {/* Intro Skip Controls */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Auto-Skip Opening Intros</div>
              <p className="text-xs text-text-muted mt-0.5">Skip channel branding promotions on start.</p>
            </div>
            <div className="flex items-center gap-2">
              <select
                value={settings.skip_intro_seconds}
                disabled={saving}
                onChange={(e) => saveSettings({ skip_intro_seconds: Number(e.target.value) })}
                className="bg-surface border border-border rounded-xl px-2.5 py-2 text-xs text-white font-semibold"
              >
                {[0, 3, 5, 6, 8, 10].map((s) => (
                  <option key={s} value={s}>
                    {s === 0 ? 'Off' : `${s}s`}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {/* Autoplay Control */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Continuous Autoplay</div>
              <p className="text-xs text-text-muted mt-0.5">Advance automatically when a video ends.</p>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() => saveSettings({ autoplay_enabled: !settings.autoplay_enabled })}
              className={`px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer ${
                settings.autoplay_enabled
                  ? 'bg-sky/20 text-sky border border-sky/40'
                  : 'bg-surface text-text-muted border border-border'
              }`}
            >
              {settings.autoplay_enabled ? 'Enabled' : 'Disabled'}
            </button>
          </div>

          {/* Multi-Kid Profiles Toggle */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Multi-Kid Profiles (Optional)</div>
              <p className="text-xs text-text-muted mt-0.5">
                Enable separate profiles and avatar switching for multiple kids. Disabled by default.
              </p>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() => saveSettings({ multi_profiles_enabled: !settings.multi_profiles_enabled })}
              className={`px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer ${
                settings.multi_profiles_enabled
                  ? 'bg-sky/20 text-sky border border-sky/40'
                  : 'bg-surface text-text-muted border border-border'
              }`}
            >
              {settings.multi_profiles_enabled ? 'Enabled' : 'Disabled'}
            </button>
          </div>

          {/* Up Next Video Sidebar Toggle */}
          <div className="p-4 rounded-xl bg-canvas-deep border border-border flex items-center justify-between gap-3">
            <div>
              <div className="text-sm font-bold text-white">Up Next Video Sidebar (Optional)</div>
              <p className="text-xs text-text-muted mt-0.5">
                Show more video suggestions beside/sliding into the player. Hidden by default for less distraction.
              </p>
            </div>
            <button
              type="button"
              disabled={saving}
              onClick={() => saveSettings({ player_sidebar_enabled: !settings.player_sidebar_enabled })}
              className={`px-3.5 py-2 rounded-xl text-xs font-bold cursor-pointer ${
                settings.player_sidebar_enabled
                  ? 'bg-sky/20 text-sky border border-sky/40'
                  : 'bg-surface text-text-muted border border-border'
              }`}
            >
              {settings.player_sidebar_enabled ? 'Enabled' : 'Disabled'}
            </button>
          </div>
        </div>
      )}

      {/* Child Profiles Manager (Only shown when Multi-Kid Profiles is enabled) */}
      {settings.multi_profiles_enabled && (
        <div className="pt-2 border-t border-border space-y-3">
          <div className="text-xs font-bold text-text-secondary uppercase tracking-wider">Child Profiles</div>
          <div className="space-y-2">
            {profiles.map((p) => (
              <ChildRulesRow
                key={p.id}
                profile={p}
                disabled={saving}
                onSave={(rules) => saveChildRules(p.id, rules)}
                onDelete={profiles.length > 1 ? () => handleDeleteProfile(p.id) : undefined}
              />
            ))}
          </div>

          <form onSubmit={handleAddProfile} className="flex items-center gap-2 max-w-sm">
            <input
              type="text"
              value={newProfileName}
              onChange={(e) => setNewProfileName(e.target.value)}
              placeholder="Add child name (e.g. Maya)"
              className="flex-1 bg-canvas-deep border border-border rounded-xl px-3 py-2 text-xs text-white outline-none focus:border-sky"
            />
            <button
              type="submit"
              disabled={saving || !newProfileName.trim()}
              className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-sky hover:bg-sky-hover disabled:opacity-40 text-white text-xs font-bold cursor-pointer"
            >
              <UserPlus className="w-3.5 h-3.5" />
              Add
            </button>
          </form>
        </div>
      )}
    </div>
  );
};
