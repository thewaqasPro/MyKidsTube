import React, { useEffect, useState } from 'react';
import { Film, Link2, Tablet } from 'lucide-react';
import { DeviceStatus, PageHeader, Row, Section } from './ui';

export interface StudioOverviewTabProps {
  totalVideos: number;
  devices: any[];
  loadingDevices: boolean;
  onNavigate: (tab: string) => void;
}

function formatDuration(seconds: number): string {
  const minutes = Math.round(seconds / 60);
  return minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h ${minutes % 60} min`;
}

export const StudioOverviewTab: React.FC<StudioOverviewTabProps> = ({
  totalVideos,
  devices,
  loadingDevices,
  onNavigate,
}) => {
  const [summary, setSummary] = useState<any>(null);
  const [hasFailed, setHasFailed] = useState(false);

  useEffect(() => {
    fetch('/api/studio/analytics?range=7d')
      .then((res) => (res.ok ? res.json() : Promise.reject()))
      .then((report: any) => setSummary(report.summary ?? {}))
      .catch(() => setHasFailed(true));
  }, []);

  return (
    <div className="space-y-6 max-w-3xl">
      <PageHeader title="Overview" />

      <button
        type="button"
        onClick={() => onNavigate('analytics')}
        className="w-full text-left p-5 bg-surface hover:bg-surface-hover border border-border rounded-2xl transition-colors cursor-pointer"
      >
        <span className="flex justify-between text-[13px]">
          <span className="text-text-secondary">Watched in the last 7 days</span>
          <span className="text-sky font-semibold">Details</span>
        </span>
        <span className="block mt-2 text-[32px] leading-tight font-bold text-white">
          {summary ? formatDuration(summary.total_seconds ?? 0) : '–'}
        </span>
        <span className="block mt-1 text-[13px] text-text-secondary">
          {hasFailed ? 'Could not load watch time.' : summary ? `${summary.total_events ?? 0} videos played` : 'Loading…'}
        </span>
      </button>

      <Section title="Kid devices">
        {devices.map((device) => (
          <Row
            key={device.id}
            icon={<Tablet />}
            title={device.device_name || 'Kids Device'}
            hint={<DeviceStatus device={device} />}
          />
        ))}
        {devices.length === 0 && loadingDevices ? (
          <Row title="Loading…" />
        ) : (
          <Row
            icon={<Link2 />}
            title={devices.length ? 'Manage devices' : "Add your kid's phone or tablet"}
            hint={devices.length ? undefined : 'Enter the code shown on it'}
            onClick={() => onNavigate('devices')}
          />
        )}
      </Section>

      <Section title="Videos">
        <Row icon={<Film />} title="Library" onClick={() => onNavigate('videos')}>
          {totalVideos} videos
        </Row>
        <Row icon={<Link2 />} title="Add videos" hint="Paste YouTube links or a playlist" href="/upload" />
      </Section>
    </div>
  );
};
