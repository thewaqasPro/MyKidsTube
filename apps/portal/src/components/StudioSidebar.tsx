import React from 'react';
import { 
  LayoutDashboard, 
  Film, 
  PlusCircle, 
  Tablet, 
  Timer,
  BarChart3, 
  Settings, 
  Home, 
} from 'lucide-react';

export interface StudioSidebarProps {
  activeTab?: string; // 'dashboard' | 'videos' | 'upload' | 'devices' | 'analytics' | 'settings'
  onSelectTab?: (tab: string) => void;
  isExpanded?: boolean;
  isMobileOpen?: boolean;
  onCloseMobile?: () => void;
}

export const StudioSidebar: React.FC<StudioSidebarProps> = ({
  activeTab = 'dashboard',
  onSelectTab,
  isExpanded = true,
  isMobileOpen = false,
  onCloseMobile,
}) => {
  const navItems = [
    {
      id: 'dashboard',
      label: 'Overview',
      icon: <LayoutDashboard className="w-5 h-5 shrink-0" />,
      href: '/studio',
    },
    {
      id: 'videos',
      label: 'Videos',
      icon: <Film className="w-5 h-5 shrink-0" />,
      href: '/studio#videos',
    },
    {
      id: 'upload',
      label: 'Add videos',
      icon: <PlusCircle className="w-5 h-5 shrink-0" />,
      href: '/upload',
    },
    {
      id: 'rules',
      label: 'Screen time',
      icon: <Timer className="w-5 h-5 shrink-0" />,
      href: '/studio#rules',
    },
    {
      id: 'devices',
      label: 'Devices',
      icon: <Tablet className="w-5 h-5 shrink-0" />,
      href: '/studio#devices',
    },
    {
      id: 'analytics',
      label: 'Watch history',
      icon: <BarChart3 className="w-5 h-5 shrink-0" />,
      href: '/studio#analytics',
    },
    {
      id: 'settings',
      label: 'Settings',
      icon: <Settings className="w-5 h-5 shrink-0" />,
      href: '/studio#settings',
    },
  ];

  const handleItemClick = (id: string, href: string) => {
    if (onSelectTab) {
      onSelectTab(id);
    }
    if (onCloseMobile) {
      onCloseMobile();
    }
    if (typeof window !== 'undefined' && window.location.pathname !== href.split('#')[0]) {
      window.location.href = href;
    }
  };

  return (
    <>
      {/* Mobile Backdrop */}
      {isMobileOpen && (
        <div
          onClick={onCloseMobile}
          className="fixed inset-0 z-40 bg-black/70 backdrop-blur-sm lg:hidden transition-opacity"
        />
      )}

      {/* Studio Sidebar Container */}
      <aside
        className={`shrink-0 z-40 bg-sidebar border-r border-border select-none flex flex-col transition-all duration-200 ${
          isMobileOpen
            ? 'fixed top-16 bottom-0 left-0 w-64 shadow-2xl z-50 overflow-y-auto custom-scrollbar'
            : isExpanded
            ? 'sticky top-16 h-[calc(100vh-4rem)] self-start w-56 hidden md:flex overflow-hidden'
            : 'sticky top-16 h-[calc(100vh-4rem)] self-start w-[76px] hidden md:flex overflow-hidden'
        }`}
      >
        {/* Sidebar Nav Links */}
        <div className="py-3 px-2.5 flex flex-col gap-1 flex-1 min-h-0 overflow-y-auto custom-scrollbar">
          {navItems.map((item) => {
            const isActive = activeTab === item.id;
            return (
              <a
                key={item.id}
                href={item.href}
                onClick={(e) => {
                  if (onSelectTab) {
                    e.preventDefault();
                    handleItemClick(item.id, item.href);
                  }
                }}
                className={`flex items-center rounded-lg transition-colors no-underline cursor-pointer ${
                  isExpanded || isMobileOpen
                    ? 'px-3 py-2.5 gap-3 justify-start'
                    : 'justify-center p-2.5'
                } ${
                  isActive
                    ? 'bg-white/10 text-text-primary'
                    : 'text-text-secondary hover:text-text-primary hover:bg-surface/60'
                }`}
                title={item.label}
              >
                <div className={isActive ? 'text-white' : 'text-text-secondary'}>
                  {item.icon}
                </div>
                {(isExpanded || isMobileOpen) && (
                  <span className="text-[14px] font-medium">{item.label}</span>
                )}
              </a>
            );
          })}
        </div>

        {/* Bottom Link: Return to Kids App */}
        <div className="p-3 border-t border-border shrink-0">
          <a
            href="/"
            className={`flex items-center justify-center rounded-lg bg-surface hover:bg-surface-elevated text-text-primary text-xs font-bold transition-all border border-border no-underline active:scale-95 ${
              isExpanded || isMobileOpen ? 'gap-2 w-full py-2.5 px-3' : 'p-2.5'
            }`}
            title="Open kids app"
          >
            <Home className="w-4 h-4" />
            {(isExpanded || isMobileOpen) && <span>Open kids app</span>}
          </a>
        </div>
      </aside>
    </>
  );
};
