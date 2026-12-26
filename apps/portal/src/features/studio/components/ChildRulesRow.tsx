import React from 'react';
import { Trash2 } from 'lucide-react';
import type { ChildProfile } from '@/types/video';
import { BedtimeFields } from './BedtimeFields';

export const LIMIT_OPTIONS = [0, 15, 30, 45, 60, 90, 120, 180];

interface ChildRulesRowProps {
  profile: ChildProfile;
  disabled: boolean;
  onSave: (rules: Record<string, unknown>) => void;
  onDelete?: () => void;
}

const selectClass = 'bg-surface border border-border rounded-xl px-2.5 py-2 text-xs text-white font-semibold';

export const ChildRulesRow: React.FC<ChildRulesRowProps> = ({ profile, disabled, onSave, onDelete }) => {
  const limit = profile.daily_limit_minutes ?? null;
  const bedtime = profile.bedtime_start === 'off' ? 'off' : profile.bedtime_start ? 'custom' : 'family';
  const limits = limit !== null && !LIMIT_OPTIONS.includes(limit) ? [...LIMIT_OPTIONS, limit] : LIMIT_OPTIONS;

  return (
    <div className="p-3.5 rounded-xl bg-canvas-deep border border-border flex flex-wrap items-center gap-3">
      <span className="text-sm text-white font-bold min-w-24">{profile.name}</span>

      <select
        aria-label={`Daily limit for ${profile.name}`}
        value={limit ?? 'family'}
        disabled={disabled}
        onChange={(e) => onSave({ daily_limit_minutes: e.target.value === 'family' ? null : Number(e.target.value) })}
        className={selectClass}
      >
        <option value="family">Family daily limit</option>
        {limits.map((m) => (
          <option key={m} value={m}>
            {m === 0 ? 'Unlimited' : `${m} min a day`}
          </option>
        ))}
      </select>

      <select
        aria-label={`Bedtime for ${profile.name}`}
        value={bedtime}
        disabled={disabled}
        onChange={(e) =>
          onSave(
            e.target.value === 'custom'
              ? { bedtime_start: '20:00', bedtime_end: '07:00' }
              : { bedtime_start: e.target.value === 'off' ? 'off' : null, bedtime_end: null }
          )
        }
        className={selectClass}
      >
        <option value="family">Family bedtime</option>
        <option value="off">No bedtime</option>
        <option value="custom">Own bedtime</option>
      </select>
      {bedtime === 'custom' && (
        <BedtimeFields
          start={profile.bedtime_start ?? null}
          end={profile.bedtime_end ?? null}
          disabled={disabled}
          onSave={(start, end) => onSave({ bedtime_start: start, bedtime_end: end })}
        />
      )}

      <button
        type="button"
        disabled={disabled}
        onClick={() => onSave({ remote_paused: !profile.remote_paused })}
        className={`px-3 py-2 rounded-xl text-xs font-bold cursor-pointer text-white ${
          profile.remote_paused ? 'bg-emerald-600 hover:bg-emerald-500' : 'bg-red-600/80 hover:bg-red-600'
        }`}
      >
        {profile.remote_paused ? 'Resume' : 'Pause'}
      </button>
      {onDelete && (
        <button
          type="button"
          onClick={onDelete}
          className="ml-auto text-text-muted hover:text-red-400 cursor-pointer"
          title={`Delete ${profile.name}`}
        >
          <Trash2 className="w-4 h-4" />
        </button>
      )}
    </div>
  );
};
