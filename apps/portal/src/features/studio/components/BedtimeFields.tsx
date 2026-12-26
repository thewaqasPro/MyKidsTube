import React, { useEffect, useState } from 'react';
import { fieldClass } from './ui';

interface BedtimeFieldsProps {
  start: string | null;
  end: string | null;
  disabled?: boolean;
  onSave: (start: string, end: string) => void;
}

/** Saves when the parent leaves a field, so a half-typed time is never sent. */
export const BedtimeFields: React.FC<BedtimeFieldsProps> = ({ start, end, disabled, onSave }) => {
  const [draft, setDraft] = useState({ start: start ?? '20:00', end: end ?? '07:00' });
  useEffect(() => setDraft({ start: start ?? '20:00', end: end ?? '07:00' }), [start, end]);

  const commit = () => {
    if (draft.start && draft.end && (draft.start !== start || draft.end !== end)) onSave(draft.start, draft.end);
  };
  const field = (key: 'start' | 'end', label: string) => (
    <input
      type="time"
      aria-label={label}
      value={draft[key]}
      disabled={disabled}
      onChange={(e) => setDraft({ ...draft, [key]: e.target.value })}
      onBlur={commit}
      className={fieldClass}
    />
  );
  return (
    <span className="inline-flex items-center gap-1.5 text-xs text-text-muted">
      {field('start', 'Bedtime starts')} to {field('end', 'Bedtime ends')}
    </span>
  );
};
