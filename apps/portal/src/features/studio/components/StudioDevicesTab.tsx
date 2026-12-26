import React from 'react';
import type { ChildProfile } from '@/types/video';
import {
  Tablet,
  Plus,
  RefreshCw,
  X,
  AlertCircle,
  CheckCircle,
} from 'lucide-react';

import { DeviceStatus, PageHeader, Row, Section, buttonClass, primaryButtonClass } from './ui';

export interface StudioDevicesTabProps {
  devicesList: any[];
  loadingDevices: boolean;
  isPairingOpen: boolean;
  onTogglePairingOpen: () => void;
  pairCode: string;
  onPairCodeChange: (val: string) => void;
  pairProfileId: string;
  onPairProfileIdChange: (val: string) => void;
  pairDeviceName: string;
  onPairDeviceNameChange: (val: string) => void;
  isSubmittingPair: boolean;
  pairError: string | null;
  pairSuccess: string | null;
  onPairSubmit: (e: React.FormEvent) => void;
  onUnpair: (id: string, name: string) => void;
  deletingDeviceId: string | null;
  onRefresh: () => void;
  initialProfiles: ChildProfile[];
}

export const StudioDevicesTab: React.FC<StudioDevicesTabProps> = ({
  devicesList,
  loadingDevices,
  isPairingOpen,
  onTogglePairingOpen,
  pairCode,
  onPairCodeChange,
  pairProfileId,
  onPairProfileIdChange,
  pairDeviceName,
  onPairDeviceNameChange,
  isSubmittingPair,
  pairError,
  pairSuccess,
  onPairSubmit,
  onUnpair,
  deletingDeviceId,
  onRefresh,
  initialProfiles,
}) => {
  return (
    <div className="space-y-6 max-w-3xl">
      <PageHeader title="Devices">
        <button onClick={onRefresh} disabled={loadingDevices} className={buttonClass}>
          <RefreshCw className={`w-3.5 h-3.5 ${loadingDevices ? 'animate-spin' : ''}`} />
          Refresh
        </button>
        <button onClick={onTogglePairingOpen} className={primaryButtonClass}>
          <Plus className="w-4 h-4" />
          Add device
        </button>
      </PageHeader>

      {/* PAIR NEW DEVICE FORM / CARD */}
      {(isPairingOpen || devicesList.length === 0) && (
        <div className="p-6 bg-surface border border-border rounded-2xl space-y-5">
          <div className="flex items-start justify-between">
            <div className="flex items-center gap-3">
              <div>
                <h2 className="text-[16px] font-bold text-white">Add a kid's device</h2>
                <p className="text-[12px] text-text-secondary">
                  Open MyKidsTube on it and enter the code it shows.
                </p>
              </div>
            </div>
            {devicesList.length > 0 && (
              <button
                onClick={onTogglePairingOpen}
                className="text-text-muted hover:text-white p-1 rounded-lg hover:bg-white/5 transition-colors cursor-pointer"
              >
                <X className="w-5 h-5" />
              </button>
            )}
          </div>

          <form onSubmit={onPairSubmit} className="space-y-4">
            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
              {/* Code Input */}
              <div>
                <label className="block text-[11px] font-semibold text-text-secondary mb-1.5">
                  Code
                </label>
                <input
                  type="text"
                  value={pairCode}
                  onChange={(e) => {
                    let val = e.target.value.toUpperCase().replace(/[^A-Z0-9-]/g, '');
                    if (val.length === 3 && !val.includes('-') && !e.target.value.endsWith('-')) {
                      val = val + '-';
                    }
                    if (val.length > 7) val = val.slice(0, 7);
                    onPairCodeChange(val);
                  }}
                  placeholder="ABC-234"
                  maxLength={7}
                  className="w-full px-4 py-2.5 bg-canvas-deep border border-border rounded-xl text-white font-mono text-[18px] tracking-wider text-center focus:outline-none focus:border-sky focus:ring-1 focus:ring-sky transition-colors uppercase placeholder-text-muted"
                />
              </div>

              {/* Child Profile */}
              <div>
                <label className="block text-[11px] font-semibold text-text-secondary mb-1.5">
                  Child
                </label>
                <select
                  value={pairProfileId}
                  onChange={(e) => onPairProfileIdChange(e.target.value)}
                  className="w-full px-3.5 py-3 bg-canvas-deep border border-border rounded-xl text-white text-[13px] focus:outline-none focus:border-sky focus:ring-1 focus:ring-sky transition-colors cursor-pointer"
                >
                  {(initialProfiles && initialProfiles.length > 0
                    ? initialProfiles
                    : [{ id: 'kids_all', name: 'All Kids' }, { id: 'kids_toddler', name: 'Little Kids' }]
                  ).map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name} {'age_bracket' in p && p.age_bracket ? `(${p.age_bracket})` : ''}
                    </option>
                  ))}
                </select>
              </div>

              {/* Device Name */}
              <div>
                <label className="block text-[11px] font-semibold text-text-secondary mb-1.5">
                  Name (optional)
                </label>
                <input
                  type="text"
                  value={pairDeviceName}
                  onChange={(e) => onPairDeviceNameChange(e.target.value)}
                  placeholder="e.g. Emma's iPad, Kids Phone"
                  maxLength={64}
                  className="w-full px-4 py-3 bg-canvas-deep border border-border rounded-xl text-white text-[13px] focus:outline-none focus:border-sky focus:ring-1 focus:ring-sky transition-colors placeholder-text-muted"
                />
              </div>
            </div>

            {pairError && (
              <div className="p-3 rounded-xl bg-red-500/10 border border-red-500/20 text-red-400 text-[12px] flex items-center gap-2">
                <AlertCircle className="w-4 h-4 flex-shrink-0" />
                <span>{pairError}</span>
              </div>
            )}

            {pairSuccess && (
              <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/20 text-emerald-400 text-[12px] flex items-center gap-2">
                <CheckCircle className="w-4 h-4 flex-shrink-0" />
                <span>{pairSuccess}</span>
              </div>
            )}

            <div className="flex items-center justify-end gap-3 pt-2">
              <button
                type="submit"
                disabled={isSubmittingPair || !pairCode.trim()}
                className="flex items-center gap-2 px-5 py-2.5 bg-coral hover:bg-coral-hover disabled:opacity-50 disabled:cursor-not-allowed text-white font-semibold text-[13px] rounded-xl transition-all cursor-pointer"
              >
                {isSubmittingPair ? (
                  <>
                    <RefreshCw className="w-4 h-4 animate-spin" />
                    Adding…
                  </>
                ) : (
                  <>
                    Add device
                  </>
                )}
              </button>
            </div>
          </form>
        </div>
      )}

      {loadingDevices && devicesList.length === 0 ? (
        <p className="text-[13px] text-text-secondary">Loading…</p>
      ) : (
        devicesList.length > 0 && (
          <Section title="Kid devices">
            {devicesList.map((dev: any) => {
              const name = dev.device_name || 'Kids Device';
              return (
                <Row key={dev.id} icon={<Tablet />} title={name} hint={<DeviceStatus device={dev} />}>
                  {dev.profile_name && dev.profile_name !== 'All Kids' && <span>{dev.profile_name}</span>}
                  {dev.app_version && <span>v{dev.app_version}</span>}
                  <button
                    onClick={() => onUnpair(dev.id, name)}
                    disabled={deletingDeviceId === dev.id}
                    className={buttonClass}
                  >
                    Unpair
                  </button>
                </Row>
              );
            })}
          </Section>
        )
      )}
    </div>
  );
};
