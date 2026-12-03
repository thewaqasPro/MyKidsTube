import React, { useState, useEffect, useMemo, useRef } from 'react';
import type { Video, Category, ChildProfile } from '@/types/video';
import { X } from 'lucide-react';
import { StudioTopBar } from './StudioTopBar';
import { StudioSidebar } from './StudioSidebar';
import { DeleteConfirmModal } from './DeleteConfirmModal';
import { BulkDeleteProgressModal } from './BulkDeleteProgressModal';
import { StudioAnalyticsView } from './StudioAnalyticsView';
import { StudioOverviewTab } from '@/features/studio/components/StudioOverviewTab';
import { StudioVideosTab } from '@/features/studio/components/StudioVideosTab';
import { StudioDevicesTab } from '@/features/studio/components/StudioDevicesTab';
import { StudioSecurityTab } from '@/features/studio/components/StudioSecurityTab';
import { useStudioDevices } from '@/features/studio/hooks/useStudioDevices';
import { useStudioSecurity } from '@/features/studio/hooks/useStudioSecurity';

export interface StudioDashboardProps {
  initialVideos: Video[];
  initialCategories: Category[];
  initialProfiles: ChildProfile[];
  initialStats: any;
  currentUser?: {
    id: string;
    name?: string;
    email?: string;
    role?: string;
  } | null;
}

export const StudioDashboard: React.FC<StudioDashboardProps> = ({
  initialVideos = [],
  initialCategories = [],
  initialProfiles = [],
  initialStats = null,
  currentUser = null,
}) => {
  const [videos, setVideos] = useState<Video[]>(initialVideos || []);
  const stats = initialStats;
  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState<'all' | 'ready' | 'pending'>('all');
  const [categoryFilter, setCategoryFilter] = useState<string>('all');
  const [isDeletingId, setIsDeletingId] = useState<string | null>(null);
  const [selectedIds, setSelectedIds] = useState<Set<string>>(new Set());
  const [lastSelectedId, setLastSelectedId] = useState<string | null>(null);
  const [notification, setNotification] = useState<{ message: string; type: 'success' | 'error' } | null>(null);

  // Modal State
  const [modalConfig, setModalConfig] = useState<{
    isOpen: boolean;
    title: string;
    message: string;
    details?: string;
    confirmLabel?: string;
    action: () => Promise<void>;
  }>({
    isOpen: false,
    title: '',
    message: '',
    action: async () => {},
  });
  const [isModalProcessing, setIsModalProcessing] = useState(false);

  // Progressive Bulk Deletion State
  const [progressState, setProgressState] = useState<{
    isOpen: boolean;
    total: number;
    current: number;
    currentTitle: string;
    isProcessing: boolean;
    successCount: number;
    failedCount: number;
    errors: Array<{ id: string; title: string; error: string }>;
  }>({
    isOpen: false,
    total: 0,
    current: 0,
    currentTitle: '',
    isProcessing: false,
    successCount: 0,
    failedCount: 0,
    errors: [],
  });
  const cancelDeleteRef = useRef(false);

  // Shell & Navigation State
  const [activeTab, setActiveTab] = useState<string>('dashboard');
  const [isSidebarExpanded, setIsSidebarExpanded] = useState(true);
  const [isMobileSidebarOpen, setIsMobileSidebarOpen] = useState(false);

  // Sub-feature Hooks
  const devices = useStudioDevices({
    initialProfiles,
    setModalConfig,
    setNotification,
  });

  const security = useStudioSecurity();

  // Synchronize URL Hash
  useEffect(() => {
    if (typeof window !== 'undefined') {
      const hash = window.location.hash.replace('#', '');
      if (hash && ['dashboard', 'videos', 'devices', 'analytics', 'settings'].includes(hash)) {
        setActiveTab(hash);
      }
    }
  }, []);

  const handleSelectTab = (tab: string) => {
    setActiveTab(tab);
    if (typeof window !== 'undefined') {
      window.location.hash = tab;
    }
  };

  useEffect(() => {
    if (activeTab === 'devices') devices.fetchDevices();
    else if (activeTab === 'settings') {
      security.fetchPasskeys();
      security.fetchSessions();
      security.fetchPinStatus();
    }
  }, [activeTab]);

  // Video Filtering & Multi-Selection
  const filteredVideos = useMemo(() => {
    return videos.filter((v) => {
      const matchesSearch =
        v.title.toLowerCase().includes(search.toLowerCase()) ||
        (v.channel_name && v.channel_name.toLowerCase().includes(search.toLowerCase())) ||
        v.id.toLowerCase().includes(search.toLowerCase());

      const matchesCategory = categoryFilter === 'all' || v.category_id === categoryFilter;
      const isReady = Boolean(v.file_verified && v.file_verified > 0) || v.status === 'ready';

      if (statusFilter === 'ready' && !isReady) return false;
      if (statusFilter === 'pending' && isReady) return false;
      return matchesSearch && matchesCategory;
    });
  }, [videos, search, categoryFilter, statusFilter]);

  const toggleVideoSelect = (id: string, e: React.MouseEvent) => {
    const next = new Set(selectedIds);
    if (e.shiftKey && lastSelectedId && lastSelectedId !== id) {
      const currentIndex = filteredVideos.findIndex((v) => v.id === id);
      const lastIndex = filteredVideos.findIndex((v) => v.id === lastSelectedId);
      if (currentIndex !== -1 && lastIndex !== -1) {
        const [start, end] = [Math.min(currentIndex, lastIndex), Math.max(currentIndex, lastIndex)];
        for (let i = start; i <= end; i++) next.add(filteredVideos[i].id);
      }
    } else {
      if (next.has(id)) next.delete(id);
      else next.add(id);
      setLastSelectedId(id);
    }
    setSelectedIds(next);
  };

  const selectAll = () => setSelectedIds(new Set(filteredVideos.map((v) => v.id)));
  const deselectAll = () => {
    setSelectedIds(new Set());
    setLastSelectedId(null);
  };

  // Video Deletion Handlers
  const confirmSingleDelete = (id: string) => {
    const vid = videos.find((v) => v.id === id);
    setModalConfig({
      isOpen: true,
      title: 'Delete Video from Catalog?',
      message: `Are you sure you want to remove "${vid?.title || id}"?`,
      details: 'This will purge the video entry from Cloudflare D1 and remove cached files.',
      confirmLabel: 'Delete Video',
      action: async () => {
        setIsDeletingId(id);
        try {
          const res = await fetch(`/api/studio/videos?id=${encodeURIComponent(id)}`, { method: 'DELETE' });
          const data = (await res.json().catch(() => ({}))) as any;
          if (res.ok) {
            setVideos((prev) => prev.filter((v) => v.id !== id));
            setSelectedIds((prev) => {
              const n = new Set(prev);
              n.delete(id);
              return n;
            });
            setNotification({ message: data?.message || 'Video deleted successfully.', type: 'success' });
            setTimeout(() => setNotification(null), 4000);
          } else {
            setNotification({ message: data?.error || data?.message || 'Failed to delete video.', type: 'error' });
            setTimeout(() => setNotification(null), 5000);
          }
        } catch (err: any) {
          setNotification({ message: err?.message || 'Network error while deleting video.', type: 'error' });
          setTimeout(() => setNotification(null), 5000);
        } finally {
          setIsDeletingId(null);
        }
      },
    });
  };

  const startProgressiveBulkDelete = async (ids: string[]) => {
    cancelDeleteRef.current = false;
    const total = ids.length;

    setProgressState({
      isOpen: true,
      total,
      current: 0,
      currentTitle: '',
      isProcessing: true,
      successCount: 0,
      failedCount: 0,
      errors: [],
    });

    let successCount = 0;
    let failedCount = 0;
    const errors: Array<{ id: string; title: string; error: string }> = [];

    for (let i = 0; i < ids.length; i++) {
      if (cancelDeleteRef.current) {
        break;
      }

      const id = ids[i];
      const vid = videos.find((v) => v.id === id);
      const title = vid?.title || id;

      setProgressState((prev) => ({
        ...prev,
        current: i + 1,
        currentTitle: title,
      }));

      try {
        const res = await fetch(`/api/studio/videos?id=${encodeURIComponent(id)}`, {
          method: 'DELETE',
        });
        const data = (await res.json().catch(() => ({}))) as any;

        if (res.ok && data?.success !== false) {
          successCount++;
          // Immediately remove this video from UI state and selection
          setVideos((prev) => prev.filter((v) => v.id !== id));
          setSelectedIds((prev) => {
            const next = new Set(prev);
            next.delete(id);
            return next;
          });
          setProgressState((prev) => ({
            ...prev,
            successCount,
          }));
        } else {
          failedCount++;
          const errMsg = data?.error || data?.message || 'Server error';
          errors.push({ id, title, error: errMsg });
          setProgressState((prev) => ({
            ...prev,
            failedCount,
            errors: [...prev.errors, { id, title, error: errMsg }],
          }));
        }
      } catch (err: any) {
        failedCount++;
        const errMsg = err?.message || 'Network error';
        errors.push({ id, title, error: errMsg });
        setProgressState((prev) => ({
          ...prev,
          failedCount,
          errors: [...prev.errors, { id, title, error: errMsg }],
        }));
      }

      // Small 60ms pause to ensure smooth animation and avoid overwhelming the connection
      await new Promise((resolve) => setTimeout(resolve, 60));
    }

    setProgressState((prev) => ({
      ...prev,
      isProcessing: false,
    }));

    if (errors.length === 0) {
      setNotification({
        message: `Successfully deleted all ${successCount} video(s) from catalog and storage.`,
        type: 'success',
      });
      setTimeout(() => setNotification(null), 5000);
    } else {
      setNotification({
        message: `Deleted ${successCount} video(s), ${failedCount} failed.`,
        type: 'error',
      });
      setTimeout(() => setNotification(null), 6000);
    }
  };

  const confirmBulkDelete = () => {
    const count = selectedIds.size;
    const ids = Array.from(selectedIds);
    setModalConfig({
      isOpen: true,
      title: `Delete ${count} Selected Videos?`,
      message: `Are you sure you want to remove ${count} videos from the catalog?`,
      details: 'Each video will be purged one by one from Cloudflare D1 and storage with real-time progress.',
      confirmLabel: `Delete ${count} Videos`,
      action: async () => {
        setModalConfig((prev) => ({ ...prev, isOpen: false }));
        await startProgressiveBulkDelete(ids);
      },
    });
  };

  return (
    <div className="min-h-screen bg-canvas text-text-primary flex flex-col font-sans">
      <StudioTopBar
        searchQuery={search}
        onSearchChange={setSearch}
        onToggleSidebar={() => {
          if (window.innerWidth < 1024) setIsMobileSidebarOpen((prev) => !prev);
          else setIsSidebarExpanded((prev) => !prev);
        }}
      />

      <div className="flex flex-1 relative overflow-x-clip">
        <StudioSidebar
          activeTab={activeTab}
          onSelectTab={handleSelectTab}
          isExpanded={isSidebarExpanded}
          isMobileOpen={isMobileSidebarOpen}
          onCloseMobile={() => setIsMobileSidebarOpen(false)}
        />

        <main className="flex-1 min-w-0 p-4 sm:p-6 md:p-8 pb-24 md:pb-8 space-y-6">
          {notification && (
            <div
              className={`p-4 rounded-xl flex items-center justify-between text-sm font-medium transition-all ${
                notification.type === 'success'
                  ? 'bg-emerald-950/60 border border-emerald-500/30 text-emerald-300'
                  : 'bg-red-950/60 border border-red-500/30 text-red-300'
              }`}
            >
              <span>{notification.message}</span>
              <button
                onClick={() => setNotification(null)}
                className="text-white/60 hover:text-white ml-4 p-1 rounded-full hover:bg-white/10"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
          )}

          {activeTab === 'dashboard' && (
            <StudioOverviewTab
              totalVideos={videos.length}
              readyCount={videos.filter((v) => Boolean(v.file_verified && v.file_verified > 0) || v.status === 'ready').length}
              pendingCount={videos.filter((v) => !(Boolean(v.file_verified && v.file_verified > 0) || v.status === 'ready')).length}
              storageUsedBytes={stats?.storage_used_bytes || 0}
              onExportLinks={() => (window.location.href = '/api/queue/pending?format=txt')}
              onNavigateToVideos={() => handleSelectTab('videos')}
            />
          )}

          {activeTab === 'videos' && (
            <StudioVideosTab
              videos={filteredVideos}
              categories={initialCategories}
              search={search}
              onSearchChange={setSearch}
              statusFilter={statusFilter}
              onStatusFilterChange={setStatusFilter}
              categoryFilter={categoryFilter}
              onCategoryFilterChange={setCategoryFilter}
              selectedIds={selectedIds}
              onToggleSelect={toggleVideoSelect}
              onSelectAll={selectAll}
              onDeselectAll={deselectAll}
              onSingleDelete={confirmSingleDelete}
              onBulkDelete={confirmBulkDelete}
              isDeletingId={isDeletingId}
            />
          )}

          {activeTab === 'devices' && (
            <StudioDevicesTab
              devicesList={devices.devicesList}
              loadingDevices={devices.loadingDevices}
              isPairingOpen={devices.isPairingOpen}
              onTogglePairingOpen={() => devices.setIsPairingOpen(!devices.isPairingOpen)}
              pairCode={devices.pairCode}
              onPairCodeChange={devices.setPairCode}
              pairProfileId={devices.pairProfileId}
              onPairProfileIdChange={devices.setPairProfileId}
              pairDeviceName={devices.pairDeviceName}
              onPairDeviceNameChange={devices.setPairDeviceName}
              isSubmittingPair={devices.isSubmittingPair}
              pairError={devices.pairError}
              pairSuccess={devices.pairSuccess}
              onPairSubmit={devices.handlePairDevice}
              onUnpair={devices.handleUnpairDevice}
              deletingDeviceId={devices.deletingDeviceId}
              onRefresh={devices.fetchDevices}
              initialProfiles={initialProfiles}
            />
          )}

          {activeTab === 'analytics' && <StudioAnalyticsView />}

          {activeTab === 'settings' && (
            <StudioSecurityTab
              currentUser={currentUser}
              onSignOut={security.handleSignOut}
              passkeysList={security.passkeysList}
              loadingPasskeys={security.loadingPasskeys}
              isAddingPasskeyOpen={security.isAddingPasskeyOpen}
              onToggleAddingPasskeyOpen={() => security.setIsAddingPasskeyOpen(!security.isAddingPasskeyOpen)}
              newPasskeyName={security.newPasskeyName}
              onNewPasskeyNameChange={security.setNewPasskeyName}
              registeringPasskey={security.registeringPasskey}
              onRegisterPasskey={security.handleRegisterPasskey}
              onDeletePasskey={security.handleDeletePasskey}
              onRefreshPasskeys={security.fetchPasskeys}
              passkeyNotice={security.passkeyNotice}
              onDismissPasskeyNotice={() => security.setPasskeyNotice(null)}
              pinStatus={security.pinStatus}
              newPin={security.newPin}
              onNewPinChange={security.setNewPin}
              confirmPin={security.confirmPin}
              onConfirmPinChange={security.setConfirmPin}
              showPin={security.showPin}
              onToggleShowPin={() => security.setShowPin(!security.showPin)}
              isUpdatingPin={security.isUpdatingPin}
              onUpdatePin={security.handleUpdatePin}
              pinNotice={security.pinNotice}
              onDismissPinNotice={() => security.setPinNotice(null)}
              sessionsList={security.sessionsList}
              loadingSessions={security.loadingSessions}
              onRefreshSessions={security.fetchSessions}
              onRevokeSession={security.handleRevokeSession}
              onRevokeOtherSessions={security.handleRevokeOtherSessions}
              revokingSessionId={security.revokingSessionId}
            />
          )}
        </main>
      </div>

      <DeleteConfirmModal
        isOpen={modalConfig.isOpen}
        title={modalConfig.title}
        message={modalConfig.message}
        details={modalConfig.details}
        confirmLabel={modalConfig.confirmLabel}
        isDeleting={isModalProcessing}
        onConfirm={async () => {
          setIsModalProcessing(true);
          try {
            await modalConfig.action();
          } finally {
            setIsModalProcessing(false);
            setModalConfig((prev) => ({ ...prev, isOpen: false }));
          }
        }}
        onCancel={() => {
          if (!isModalProcessing) setModalConfig((prev) => ({ ...prev, isOpen: false }));
        }}
      />

      <BulkDeleteProgressModal
        isOpen={progressState.isOpen}
        total={progressState.total}
        current={progressState.current}
        currentTitle={progressState.currentTitle}
        isProcessing={progressState.isProcessing}
        successCount={progressState.successCount}
        failedCount={progressState.failedCount}
        errors={progressState.errors}
        onCancel={() => {
          cancelDeleteRef.current = true;
        }}
        onClose={() => {
          setProgressState((prev) => ({ ...prev, isOpen: false }));
          deselectAll();
        }}
      />

      {/* Mobile Bottom Navigation Bar (Phone Parent Control View) */}
      <nav className="md:hidden fixed bottom-0 left-0 right-0 z-40 bg-sidebar/95 backdrop-blur border-t border-border px-2 py-1.5 flex items-center justify-around">
        {[
          { id: 'dashboard', label: 'Home' },
          { id: 'videos', label: 'Videos' },
          { id: 'devices', label: 'Devices' },
          { id: 'analytics', label: 'Stats' },
          { id: 'settings', label: 'Rules' },
        ].map((tab) => {
          const active = activeTab === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
              onClick={() => handleSelectTab(tab.id)}
              className={`px-3 py-1.5 rounded-xl text-[11px] font-bold transition-colors cursor-pointer ${
                active ? 'bg-surface text-sky border border-border' : 'text-text-secondary hover:text-white'
              }`}
            >
              {tab.label}
            </button>
          );
        })}
      </nav>
    </div>
  );
};
