import React from 'react';
import { ChevronRight } from 'lucide-react';

/** Shared look of the Studio, matching the parent area of the app. */
export const buttonClass =
  'inline-flex items-center justify-center gap-2 h-9 px-4 rounded-lg text-[13px] font-semibold text-white bg-surface-elevated border border-border-strong hover:bg-surface-hover disabled:opacity-50 transition-colors cursor-pointer no-underline';
export const primaryButtonClass =
  'inline-flex items-center justify-center gap-2 h-9 px-4 rounded-lg text-[13px] font-semibold text-white bg-coral hover:bg-coral-hover disabled:opacity-50 transition-colors cursor-pointer no-underline';
export const fieldClass =
  'h-9 px-3 rounded-lg text-[13px] text-white bg-surface-elevated border border-border-strong focus:outline-none focus:border-sky disabled:opacity-50';

export const PageHeader: React.FC<{ title: string; children?: React.ReactNode }> = ({ title, children }) => (
  <div className="flex flex-wrap items-center justify-between gap-3 min-h-9">
    <h1 className="text-[22px] font-bold text-white tracking-tight">{title}</h1>
    {children && <div className="flex flex-wrap items-center gap-2">{children}</div>}
  </div>
);

export const Section: React.FC<{ title: string; action?: React.ReactNode; children: React.ReactNode }> = ({
  title,
  action,
  children,
}) => (
  <section>
    <div className="flex items-center justify-between gap-3 min-h-9 px-1 mb-1">
      <h2 className="text-[13px] font-semibold text-text-secondary">{title}</h2>
      {action}
    </div>
    <div className="bg-surface border border-border rounded-2xl divide-y divide-border overflow-hidden">{children}</div>
  </section>
);

interface RowProps {
  icon?: React.ReactNode;
  title: string;
  hint?: React.ReactNode;
  /** Makes the whole row a link. */
  href?: string;
  onClick?: () => void;
  children?: React.ReactNode;
}

export const Row: React.FC<RowProps> = ({ icon, title, hint, href, onClick, children }) => {
  const content = (
    <>
      {icon && <span className="text-text-secondary shrink-0 [&>svg]:w-5 [&>svg]:h-5">{icon}</span>}
      <span className="flex-1 min-w-[45%]">
        <span className="block text-[14px] font-medium text-white">{title}</span>
        {hint && <span className="block text-[13px] text-text-secondary mt-0.5 break-words [overflow-wrap:anywhere]">{hint}</span>}
      </span>
      {children && <span className="flex flex-wrap items-center gap-2 text-[13px] text-text-secondary">{children}</span>}
      {(href || onClick) && <ChevronRight className="w-4 h-4 text-text-muted shrink-0" />}
    </>
  );
  const className = 'w-full flex flex-wrap sm:flex-nowrap items-center gap-x-4 gap-y-2 px-4 py-3.5 text-left no-underline';
  const linkClass = `${className} hover:bg-surface-hover transition-colors cursor-pointer`;
  if (href) return <a href={href} className={linkClass}>{content}</a>;
  if (onClick) return <button type="button" onClick={onClick} className={linkClass}>{content}</button>;
  return <div className={className}>{content}</div>;
};

interface ToggleProps {
  label: string;
  checked: boolean;
  disabled?: boolean;
  isWarning?: boolean;
  onChange: (checked: boolean) => void;
}

export const Toggle: React.FC<ToggleProps> = ({ label, checked, disabled, isWarning, onChange }) => (
  <button
    type="button"
    role="switch"
    aria-checked={checked}
    aria-label={label}
    disabled={disabled}
    onClick={() => onChange(!checked)}
    className={`relative w-11 h-6 rounded-full border transition-colors cursor-pointer disabled:opacity-60 shrink-0 ${
      checked ? (isWarning ? 'bg-sun border-sun' : 'bg-coral border-coral') : 'bg-transparent border-white/25'
    }`}
  >
    <span
      className={`absolute top-[3px] left-[3px] w-4 h-4 rounded-full transition-transform ${
        checked ? 'translate-x-5 bg-white' : 'bg-text-secondary'
      }`}
    />
  </button>
);

/** Devices report in at most every 5 minutes, so anything within 7 counts as active. */
export function lastSeenLabel(iso?: string | null): string {
  if (!iso) return 'Not seen yet';
  const minutes = Math.floor((Date.now() - new Date(iso).getTime()) / 60_000);
  if (minutes < 7) return 'Active now';
  if (minutes < 60) return `Last seen ${minutes} min ago`;
  if (minutes < 48 * 60) return `Last seen ${Math.floor(minutes / 60)} h ago`;
  return `Last seen ${Math.floor(minutes / 1440)} days ago`;
}

export const DeviceStatus: React.FC<{ device: any }> = ({ device }) => {
  const label = device.status === 'paired' ? lastSeenLabel(device.last_seen_at) : 'Waiting for approval';
  const color = label === 'Active now' ? 'bg-mint' : device.status === 'paired' ? 'bg-text-muted' : 'bg-sun';
  return (
    <span className="inline-flex items-center gap-2">
      <span className={`w-[7px] h-[7px] rounded-full ${color}`} />
      {label}
    </span>
  );
};
