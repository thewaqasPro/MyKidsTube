import React, { useEffect, useState } from 'react';
import { BedtimeFields } from './BedtimeFields';
import { ChildRulesRow, LIMIT_OPTIONS } from './ChildRulesRow';
import { PageHeader, Row, Section, Toggle, buttonClass, fieldClass, primaryButtonClass } from './ui';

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

export const StudioRulesTab: React.FC = () => {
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
        setNotice('Child added');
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
        setNotice('Child removed');
        setTimeout(() => setNotice(null), 3000);
      }
    } finally {
      setSaving(false);
    }
  };

  const toggle = (key: 'autoplay_enabled' | 'player_sidebar_enabled' | 'multi_profiles_enabled', label: string) => (
    <Toggle label={label} checked={settings[key]} disabled={saving} onChange={(on) => saveSettings({ [key]: on })} />
  );
  const limits = LIMIT_OPTIONS.includes(settings.daily_limit_minutes)
    ? LIMIT_OPTIONS
    : [...LIMIT_OPTIONS, settings.daily_limit_minutes];

  return (
    <div className="space-y-6 max-w-3xl">
      <PageHeader title="Screen time">
        <span role="status" className={`text-[13px] ${failure ? 'text-red-400' : 'text-text-secondary'}`}>
          {failure ?? notice ?? (saving ? 'Saving…' : '')}
        </span>
      </PageHeader>

      {loading ? (
        <p className="text-[13px] text-text-secondary">Loading…</p>
      ) : (
        <>
          <Section title="Rules for all kids">
            <Row
              title="Pause all devices"
              hint={settings.remote_paused ? 'Videos are stopped now' : 'Stops videos on every kid device'}
            >
              <Toggle
                label="Pause all devices"
                isWarning
                checked={settings.remote_paused}
                disabled={saving}
                onChange={(on) => saveSettings({ remote_paused: on })}
              />
            </Row>
            <Row title="Daily limit" hint="Videos stop when the time is used up">
              <select
                aria-label="Daily limit"
                value={settings.daily_limit_minutes}
                disabled={saving}
                onChange={(e) => saveSettings({ daily_limit_minutes: Number(e.target.value) })}
                className={fieldClass}
              >
                {limits.map((m) => (
                  <option key={m} value={m}>
                    {m === 0 ? 'Unlimited' : `${m} min`}
                  </option>
                ))}
              </select>
            </Row>
            <Row title="Bedtime" hint="No videos during the night">
              {settings.bedtime_start && (
                <BedtimeFields
                  start={settings.bedtime_start}
                  end={settings.bedtime_end}
                  disabled={saving}
                  onSave={(start, end) => saveSettings({ bedtime_start: start, bedtime_end: end })}
                />
              )}
              <Toggle
                label="Bedtime"
                checked={!!settings.bedtime_start}
                disabled={saving}
                onChange={(on) =>
                  saveSettings(
                    on
                      ? { bedtime_start: '20:00', bedtime_end: '07:00' }
                      : { bedtime_start: null, bedtime_end: null }
                  )
                }
              />
            </Row>
          </Section>

          <Section title="Kids">
            <Row title="Separate kid profiles" hint="For families with more than one child">
              {toggle('multi_profiles_enabled', 'Separate kid profiles')}
            </Row>
            {settings.multi_profiles_enabled &&
              profiles.map((p) => (
                <ChildRulesRow
                  key={p.id}
                  profile={p}
                  disabled={saving}
                  onSave={(rules) => saveChildRules(p.id, rules)}
                  onDelete={profiles.length > 1 ? () => handleDeleteProfile(p.id) : undefined}
                />
              ))}
            {settings.multi_profiles_enabled && (
              <form onSubmit={handleAddProfile} className="flex items-center gap-2 px-4 py-3.5">
                <input
                  type="text"
                  aria-label="Child name"
                  value={newProfileName}
                  onChange={(e) => setNewProfileName(e.target.value)}
                  placeholder="Child name"
                  className={`${fieldClass} flex-1 max-w-xs`}
                />
                <button type="submit" disabled={saving || !newProfileName.trim()} className={primaryButtonClass}>
                  Add child
                </button>
              </form>
            )}
          </Section>

          <Section title="Playback">
            <Row title="Autoplay" hint="Play the next video automatically">
              {toggle('autoplay_enabled', 'Autoplay')}
            </Row>
            <Row title="Up next list" hint="Let kids pick another video while watching">
              {toggle('player_sidebar_enabled', 'Up next list')}
            </Row>
            <Row title="Skip intros" hint="Skips the first seconds of a video">
              <select
                aria-label="Skip intros"
                value={settings.skip_intro_seconds}
                disabled={saving}
                onChange={(e) => saveSettings({ skip_intro_seconds: Number(e.target.value) })}
                className={fieldClass}
              >
                {[0, 3, 5, 6, 8, 10].map((s) => (
                  <option key={s} value={s}>
                    {s === 0 ? 'Off' : `${s} seconds`}
                  </option>
                ))}
              </select>
            </Row>
          </Section>

          <Section title="Help">
            <Row title="Forgot the PIN on a kid device?" hint="Sets every paired kid device back to PIN 1234">
              <button
                type="button"
                disabled={saving}
                onClick={() => {
                  if (window.confirm('Reset the app PIN on all paired kid devices? Choose a new one on each device right after.'))
                    saveSettings({ reset_device_pins: true });
                }}
                className={buttonClass}
              >
                Reset PINs
              </button>
            </Row>
          </Section>
        </>
      )}
    </div>
  );
};
