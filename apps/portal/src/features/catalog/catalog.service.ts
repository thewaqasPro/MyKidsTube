import type { DrizzleDb } from '@/db';
import { CatalogRepository } from './catalog.repository';
import { getR2Bucket } from '@/lib/r2';
import { cleanupVpsMedia } from '@/lib/vpsCleanup';
import * as schema from '@/db/schema';
import { and, eq } from 'drizzle-orm';
import type { Video } from '@/types/video';

export interface DeleteVideosResult {
  deletedCount: number;
  deletedIds: string[];
  vpsCleanup: {
    requested: boolean;
    success?: boolean;
    deletedFiles?: string[];
  };
}

export class CatalogService {
  static async listVideos(db: DrizzleDb, familyId = 'default_family'): Promise<Video[]> {
    return CatalogRepository.getAllVideos(db, familyId);
  }

  static async deleteVideo(
    db: DrizzleDb,
    id: string,
    context?: unknown,
    familyId?: string
  ): Promise<{ success: boolean; notFound?: boolean; vpsCleanup?: boolean }> {
    const found = await CatalogRepository.getVideoById(db, id, familyId);
    if (!found) {
      return {
        success: false,
        notFound: true,
      };
    }

    // 1. Delete database record first to guarantee catalog consistency
    await CatalogRepository.deleteVideoById(db, found.id, familyId);

    // 2. Only delete shared media assets (R2 / VPS) if NO other family references the same YouTube ID
    const ytId = found.youtube_id || found.id;
    const remainingRefs = await CatalogRepository.countByYoutubeId(db, ytId).catch(() => 1);
    let vpsSuccess = false;

    if (remainingRefs === 0) {
      const r2 = await getR2Bucket(context).catch(() => null);
      if (r2) {
        const toDelete: string[] = [];
        if (found.thumbnail_file) {
          toDelete.push(`thumbnails/${found.thumbnail_file}`, `thumbs/${found.thumbnail_file}`, found.thumbnail_file);
        }
        if (found.video_file) {
          toDelete.push(`videos/${found.video_file}`, found.video_file);
        }
        const uniqueKeys = Array.from(new Set(toDelete.filter(Boolean)));
        if (uniqueKeys.length > 0) {
          try {
            await r2.delete(uniqueKeys);
          } catch (r2Err) {
            console.warn('R2 delete error for video:', found.id, r2Err);
          }
        }
      }

      try {
        const vpsRes = await cleanupVpsMedia([ytId], context);
        vpsSuccess = Boolean(vpsRes.success);
      } catch (e) {
        console.warn('VPS cleanup trigger failed for video:', ytId, e);
      }
    }

    return {
      success: true,
      vpsCleanup: vpsSuccess,
    };
  }

  static async deleteVideos(
    db: DrizzleDb,
    ids: string[],
    context?: unknown,
    familyId?: string
  ): Promise<DeleteVideosResult> {
    if (ids.length === 0) {
      return {
        deletedCount: 0,
        deletedIds: [],
        vpsCleanup: { requested: false },
      };
    }

    // 1. Fetch matching videos scoped to familyId
    const foundVideos = await CatalogRepository.getVideosByIds(db, ids, familyId);
    const existingIds = foundVideos.map((v) => v.id);

    if (existingIds.length === 0) {
      return {
        deletedCount: 0,
        deletedIds: [],
        vpsCleanup: { requested: false },
      };
    }

    // 2. Delete database records first
    await CatalogRepository.deleteVideosByIds(db, existingIds, familyId);

    // 3. Only clean up media files whose youtube_id has 0 remaining references across all families
    const unreferencedVideos: Video[] = [];
    for (const v of foundVideos) {
      const ytId = v.youtube_id || v.id;
      const refs = await CatalogRepository.countByYoutubeId(db, ytId).catch(() => 1);
      if (refs === 0) {
        unreferencedVideos.push(v);
      }
    }

    const r2 = await getR2Bucket(context).catch(() => null);
    if (r2 && unreferencedVideos.length > 0) {
      try {
        const toDelete: string[] = [];
        for (const v of unreferencedVideos) {
          if (v.thumbnail_file) {
            toDelete.push(`thumbnails/${v.thumbnail_file}`, `thumbs/${v.thumbnail_file}`, v.thumbnail_file);
          }
          if (v.video_file) {
            toDelete.push(`videos/${v.video_file}`, v.video_file);
          }
        }
        const uniqueKeys = Array.from(new Set(toDelete.filter(Boolean)));
        if (uniqueKeys.length > 0) {
          await r2.delete(uniqueKeys);
        }
      } catch (r2Err) {
        console.warn('R2 batch cleanup error:', r2Err);
      }
    }

    let vpsResult = { requested: false as boolean, success: false, deletedFiles: [] as string[] };
    if (unreferencedVideos.length > 0) {
      try {
        const ytIds = Array.from(new Set(unreferencedVideos.map((v) => v.youtube_id || v.id)));
        const vpsRes = await cleanupVpsMedia(ytIds, context);
        vpsResult = {
          requested: true,
          success: vpsRes.success,
          deletedFiles: vpsRes.deleted_files || vpsRes.deleted_ids || [],
        };
      } catch (e) {
        console.warn('VPS cleanup trigger failed:', e);
      }
    }

    return {
      deletedCount: existingIds.length,
      deletedIds: existingIds,
      vpsCleanup: vpsResult,
    };
  }

  static async updateVideoStatus(
    db: DrizzleDb,
    id: string,
    status: 'pending_download' | 'ready' | 'error',
    familyId?: string
  ): Promise<boolean> {
    const whereClause = familyId
      ? and(eq(schema.videos.id, id), eq(schema.videos.familyId, familyId))
      : eq(schema.videos.id, id);
    const res = await db
      .update(schema.videos)
      .set({ status })
      .where(whereClause);
    return Boolean(res);
  }
}
