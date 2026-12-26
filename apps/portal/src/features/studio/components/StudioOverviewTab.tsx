import React from 'react';
import { Film, Upload, ArrowRight } from 'lucide-react';

export interface StudioOverviewTabProps {
  totalVideos: number;
  onNavigateToVideos?: () => void;
}

export const StudioOverviewTab: React.FC<StudioOverviewTabProps> = ({
  totalVideos,
  onNavigateToVideos,
}) => {
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-[22px] font-bold text-white tracking-tight">Studio Dashboard</h1>
        <p className="text-[13px] text-text-muted">
          Your family's video catalog at a glance.
        </p>
      </div>

      {/* Analytics Metric Cards */}
      <section className="grid grid-cols-1 sm:grid-cols-2 gap-4">
        {/* Total Videos Card */}
        <div className="p-5 bg-surface border-2 border-border rounded-3xl flex flex-col justify-between shadow-lg">
          <div className="flex items-center justify-between text-text-secondary">
            <span className="text-xs font-bold uppercase tracking-wider">Catalog Inventory</span>
            <Film className="w-4 h-4 text-coral" />
          </div>
          <div className="mt-4">
            <span className="text-3xl font-display font-black text-white">{totalVideos}</span>
            <span className="text-xs text-text-secondary ml-2 font-medium">Videos</span>
          </div>
          {onNavigateToVideos && (
            <button
              onClick={onNavigateToVideos}
              className="mt-3 text-xs text-sky hover:underline flex items-center gap-1 font-bold cursor-pointer"
            >
              <span>Manage catalog</span>
              <ArrowRight className="w-3.5 h-3.5" />
            </button>
          )}
        </div>

        <a
          href="/upload"
          className="p-5 bg-surface hover:bg-surface-hover border-2 border-border rounded-3xl flex flex-col justify-between shadow-lg no-underline transition-colors"
        >
          <div className="flex items-center justify-between text-text-secondary">
            <span className="text-xs font-bold uppercase tracking-wider">Add videos</span>
            <Upload className="w-4 h-4 text-sky" />
          </div>
          <p className="mt-4 text-xs text-text-secondary font-medium leading-relaxed">
            Paste YouTube links or import a whole playlist.
          </p>
        </a>
      </section>

    </div>
  );
};
