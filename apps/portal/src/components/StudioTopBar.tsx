import React from 'react';
import { Menu, Search, Plus } from 'lucide-react';
import { primaryButtonClass } from '@/features/studio/components/ui';

export interface StudioTopBarProps {
  onToggleSidebar?: () => void;
  searchQuery?: string;
  onSearchChange?: (q: string) => void;
}

export const StudioTopBar: React.FC<StudioTopBarProps> = ({ onToggleSidebar, searchQuery = '', onSearchChange }) => (
  <header className="sticky top-0 z-50 flex items-center justify-between gap-4 h-16 px-4 sm:px-6 bg-sidebar border-b border-border">
    <div className="flex items-center gap-2">
      {onToggleSidebar && (
        <button
          onClick={onToggleSidebar}
          aria-label="Toggle menu"
          className="p-2 -ml-2 rounded-lg text-text-secondary hover:text-white hover:bg-white/10 transition-colors cursor-pointer"
        >
          <Menu className="w-5 h-5" />
        </button>
      )}
      <a href="/studio" className="flex items-baseline gap-2 no-underline text-white">
        <span className="text-[17px] font-bold tracking-tight">MyKidsTube</span>
        <span className="hidden sm:inline text-[13px] text-text-secondary">Parents</span>
      </a>
    </div>

    {onSearchChange && (
      <div className="relative flex-1 max-w-md hidden md:block">
        <Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-text-muted" />
        <input
          type="search"
          aria-label="Search videos"
          value={searchQuery}
          onChange={(e) => onSearchChange(e.target.value)}
          placeholder="Search videos"
          className="w-full h-9 pl-9 pr-3 rounded-lg text-[13px] text-white placeholder-text-muted bg-surface border border-border focus:outline-none focus:border-sky"
        />
      </div>
    )}

    <a href="/upload" className={primaryButtonClass}>
      <Plus className="w-4 h-4" />
      <span className="sm:hidden">Add</span>
      <span className="hidden sm:inline">Add videos</span>
    </a>
  </header>
);
