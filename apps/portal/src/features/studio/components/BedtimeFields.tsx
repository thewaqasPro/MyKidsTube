import React, { useEffect, useState } from 'react';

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
      className="bg-surface border border-border rounded-xl px-2.5 py-2 text-xs text-white font-semibold"
    />
  );
  return (
    <span className="inline-flex items-center gap-1.5 text-xs text-text-muted">
      {field('start', 'Bedtime starts')} to {field('end', 'Bedtime ends')}
    </span>
  );
};
