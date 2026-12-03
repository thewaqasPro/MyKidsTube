import { eq, inArray, desc, asc, sql, or, and, isNull } from 'drizzle-orm';
import type { DrizzleDb } from '@/db';
import * as schema from '@/db/schema';
import type { Video, Category } from '@/types/video';

export function mapVideoRowToVideo(row: typeof schema.videos.$inferSelect): Video {
  return {
    id: row.id,
    title: row.title,
    duration: row.duration ?? 0,
    duration_formatted: row.durationFormatted ?? '00:00',
    category_id: row.categoryId,
    source_url: row.sourceUrl ?? undefined,
    video_file: row.videoFile,
    thumbnail_file: row.thumbnailFile,
    channel_name: row.channelName ?? '',
    channel_icon: row.channelIcon ?? '',
    views: row.views ?? 0,
    watch_seconds: row.watchSeconds ?? 0,
    file_verified: row.fileVerified ?? 0,
    youtube_id: row.youtubeId ?? undefined,
    status: (row.status as any) ?? 'pending_download',
    created_at: row.createdAt,
  };
}

export function mapCategoryRowToCategory(row: typeof schema.categories.$inferSelect): Category {
  return {
    id: row.id,
    name: row.name,
    icon: row.icon ?? 'category',
    display_order: row.displayOrder ?? 0,
  };
}

export class CatalogRepository {
  static async getAllVideos(db: DrizzleDb, familyId = 'default_family'): Promise<Video[]> {
    const rows = await db
      .select()
      .from(schema.videos)
      .where(eq(schema.videos.familyId, familyId))
      .orderBy(desc(schema.videos.createdAt));
    return rows.map(mapVideoRowToVideo);
  }

  static async getVideosByProfile(
    db: DrizzleDb,
    profileId?: string,
    familyId = 'default_family'
  ): Promise<Video[]> {
    const allVideos = await this.getAllVideos(db, familyId);
    if (allVideos.length === 0) return [];

    const familyVideoIds = allVideos.map((v) => v.id);
    const allAssigned = await db
      .select({
        videoId: schema.profileVideoAssignments.videoId,
        profileId: schema.profileVideoAssignments.profileId,
      })
      .from(schema.profileVideoAssignments)
      .where(inArray(schema.profileVideoAssignments.videoId, familyVideoIds));

    const anyAssignedIds = new Set(allAssigned.map((r) => r.videoId));

    if (!profileId || profileId === 'kids_all') {
      return allVideos.map((v) => ({ ...v, profile_id: profileId || 'kids_all' }));
    }

    const eligibleIds = new Set(
      allAssigned
        .filter((r) => r.profileId === profileId || r.profileId === 'kids_all')
        .map((r) => r.videoId)
    );

    return allVideos
      .filter((v) => eligibleIds.has(v.id) || !anyAssignedIds.has(v.id))
      .map((v) => ({ ...v, profile_id: profileId }));
  }

  static async getAllCategories(db: DrizzleDb, familyId = 'default_family'): Promise<Category[]> {
    const rows = await db
      .select()
      .from(schema.categories)
      .where(or(isNull(schema.categories.familyId), eq(schema.categories.familyId, familyId)))
      .orderBy(asc(schema.categories.displayOrder));
    return rows.map(mapCategoryRowToCategory);
  }

  static async getVideoById(db: DrizzleDb, id: string, familyId?: string): Promise<Video | null> {
    const idFilter = or(eq(schema.videos.id, id), eq(schema.videos.youtubeId, id));
    const whereClause = familyId ? and(eq(schema.videos.familyId, familyId), idFilter) : idFilter;
    const row = await db.select().from(schema.videos).where(whereClause).get();
    return row ? mapVideoRowToVideo(row) : null;
  }

  static async getVideosByIds(db: DrizzleDb, ids: string[], familyId?: string): Promise<Video[]> {
    if (ids.length === 0) return [];
    const chunkSize = 50;
    const allVideos: Video[] = [];
    for (let i = 0; i < ids.length; i += chunkSize) {
      const chunk = ids.slice(i, i + chunkSize);
      const idMatch = or(inArray(schema.videos.id, chunk), inArray(schema.videos.youtubeId, chunk));
      const whereClause = familyId ? and(eq(schema.videos.familyId, familyId), idMatch) : idMatch;
      const rows = await db.select().from(schema.videos).where(whereClause);
      allVideos.push(...rows.map(mapVideoRowToVideo));
    }
    return allVideos;
  }

  static async countByYoutubeId(db: DrizzleDb, youtubeId: string): Promise<number> {
    const res = await db
      .select({ count: sql<number>`count(*)` })
      .from(schema.videos)
      .where(eq(schema.videos.youtubeId, youtubeId))
      .get();
    return Number(res?.count ?? 0);
  }

  static async deleteVideoById(db: DrizzleDb, id: string, familyId?: string): Promise<boolean> {
    const found = await this.getVideoById(db, id, familyId);
    if (!found) return false;

    try {
      await db
        .delete(schema.profileVideoAssignments)
        .where(eq(schema.profileVideoAssignments.videoId, found.id));
    } catch (err) {
      console.warn('Error clearing profile assignments for video:', found.id, err);
    }

    try {
      await db
        .delete(schema.watchEvents)
        .where(eq(schema.watchEvents.videoId, found.id));
    } catch (err) {
      console.warn('Error clearing watch events for video:', found.id, err);
    }

    const whereClause = familyId
      ? and(eq(schema.videos.id, found.id), eq(schema.videos.familyId, familyId))
      : eq(schema.videos.id, found.id);

    const res = await db.delete(schema.videos).where(whereClause);
    return Boolean(res);
  }

  static async deleteVideosByIds(db: DrizzleDb, ids: string[], familyId?: string): Promise<number> {
    if (ids.length === 0) return 0;

    const foundVideos = await this.getVideosByIds(db, ids, familyId);
    const resolvedIds = foundVideos.map((v) => v.id);
    if (resolvedIds.length === 0) return 0;

    const chunkSize = 50;
    let totalDeleted = 0;

    for (let i = 0; i < resolvedIds.length; i += chunkSize) {
      const chunk = resolvedIds.slice(i, i + chunkSize);

      try {
        await db
          .delete(schema.profileVideoAssignments)
          .where(inArray(schema.profileVideoAssignments.videoId, chunk));
      } catch (err) {
        console.warn('Error clearing profile assignments:', err);
      }

      try {
        await db
          .delete(schema.watchEvents)
          .where(inArray(schema.watchEvents.videoId, chunk));
      } catch (err) {
        console.warn('Error clearing watch events:', err);
      }

      const whereClause = familyId
        ? and(inArray(schema.videos.id, chunk), eq(schema.videos.familyId, familyId))
        : inArray(schema.videos.id, chunk);

      const res = await db.delete(schema.videos).where(whereClause);
      totalDeleted += (res as any)?.rowsAffected ?? (res as any)?.meta?.changes ?? chunk.length;
    }

    return totalDeleted;
  }

  static async getStudioStorageStats(db: DrizzleDb, familyId = 'default_family') {
    const countRes = await db
      .select({
        total: sql<number>`count(*)`,
        ready: sql<number>`sum(case when ${schema.videos.status} = 'ready' then 1 else 0 end)`,
        pending: sql<number>`sum(case when ${schema.videos.status} != 'ready' then 1 else 0 end)`,
        totalBytes: sql<number>`sum(${schema.videos.fileSizeBytes})`,
      })
      .from(schema.videos)
      .where(eq(schema.videos.familyId, familyId))
      .get();

    return {
      totalVideos: countRes?.total ?? 0,
      readyVideos: countRes?.ready ?? 0,
      pendingVideos: countRes?.pending ?? 0,
      storageUsedBytes: countRes?.totalBytes ?? 0,
    };
  }

  static async upsertVideo(db: DrizzleDb, params: UpsertVideoParams): Promise<string> {
    const now = new Date().toISOString();
    const familyId = params.familyId || 'default_family';
    const youtubeId = params.youtubeId || params.id;
    const rowId = familyId === 'default_family' ? youtubeId : `${familyId}__${youtubeId}`;
    const isShort = params.categoryId === 'shorts' || params.sourceUrl?.includes('/shorts/');
    const duration = params.duration !== undefined ? params.duration : 0;
    const durationFormatted =
      params.durationFormatted ||
      (duration > 0
        ? `${Math.floor(duration / 60)}:${(duration % 60).toString().padStart(2, '0')}`
        : '--:--');
    const categoryId = params.categoryId || (isShort ? 'shorts' : 'cartoons');
    const sourceUrl =
      params.sourceUrl ||
      (isShort
        ? `https://www.youtube.com/shorts/${youtubeId}`
        : `https://www.youtube.com/watch?v=${youtubeId}`);
    const videoFile = `${youtubeId}.mp4`;
    const thumbFile = `${youtubeId}.webp`;
    const channelIcon = params.channelIcon || params.thumbnailUrl || '';
    const channelName = params.channelName || 'YouTube Kids';
    const quality = params.quality || '720p';
    const status = params.status || 'pending_download';
    const fileVerified = params.fileVerified ?? 0;

    await db
      .insert(schema.videos)
      .values({
        id: rowId,
        familyId,
        title: params.title,
        duration,
        durationFormatted,
        categoryId,
        sourceUrl,
        videoFile,
        thumbnailFile: thumbFile,
        fileSizeBytes: 0,
        quality,
        createdAt: now,
        channelName,
        channelIcon,
        status,
        youtubeId,
        fileVerified,
        views: 0,
        watchSeconds: 0,
      })
      .onConflictDoUpdate({
        target: schema.videos.id,
        set: {
          title: params.title,
          categoryId,
          channelName,
          channelIcon,
          sourceUrl,
          youtubeId,
          status,
        },
      });

    // Resolve valid profile IDs belonging to this family to satisfy FK constraint safely
    const familyProfiles = await db
      .select({ id: schema.childProfiles.id })
      .from(schema.childProfiles)
      .where(eq(schema.childProfiles.familyId, familyId));

    const validFamilyProfileIds = new Set(familyProfiles.map((p) => p.id));
    let profileIds = (params.allowedProfileIds || []).filter((pId) => validFamilyProfileIds.has(pId));
    if (profileIds.length === 0 && familyProfiles.length > 0) {
      profileIds = familyProfiles.map((p) => p.id);
    }

    for (const pId of profileIds) {
      await db
        .insert(schema.profileVideoAssignments)
        .values({
          profileId: pId,
          videoId: rowId,
          categoryId,
          createdAt: now,
        })
        .onConflictDoNothing()
        .catch(() => null);
    }

    return rowId;
  }
}

export interface UpsertVideoParams {
  id: string; // Plain 11-char YouTube ID (or scoped ID)
  youtubeId?: string;
  familyId?: string;
  title: string;
  duration?: number;
  durationFormatted?: string;
  categoryId?: string;
  sourceUrl?: string;
  channelName?: string;
  channelIcon?: string;
  thumbnailUrl?: string;
  quality?: string;
  status?: string;
  allowedProfileIds?: string[];
  fileVerified?: number;
}
