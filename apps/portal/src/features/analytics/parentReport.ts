import type { D1Database } from '@cloudflare/workers-types';

export interface ParentReportFilter {
  familyId: string;
  profileId?: string | null;
  deviceId?: string | null;
  /** Minutes ahead of UTC on the parent's phone, so "today" means their today. */
  tzOffsetMinutes: number;
  now?: number;
}

const DAY_MS = 86_400_000;
const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const num = (value: unknown) => Number(value ?? 0);

/** Watch analytics in the exact shape the app's own on-device analytics use, so one screen shows both. */
export async function getParentReport(db: D1Database, filter: ParentReportFilter) {
  const { familyId, profileId, deviceId, tzOffsetMinutes, now = Date.now() } = filter;
  const offsetMs = tzOffsetMinutes * 60_000;
  const startOfToday = Math.floor((now + offsetMs) / DAY_MS) * DAY_MS - offsetMs;
  const iso = (ms: number) => new Date(ms).toISOString();

  const conditions = ['e.family_id = ?'];
  const args: unknown[] = [familyId];
  if (profileId && profileId !== 'all') {
    conditions.push('e.profile_id = ?');
    args.push(profileId);
  }
  if (deviceId && deviceId !== 'all') {
    conditions.push('e.device_id = ?');
    args.push(deviceId);
  }
  const where = conditions.join(' AND ');
  const query = (sql: string, extra: unknown[] = []) => db.prepare(sql).bind(...args, ...extra);

  const videoColumns = `COALESCE(v.youtube_id, e.video_id) AS video_id, COALESCE(v.title, 'Removed video') AS title,
    COALESCE(v.channel_name, '') AS channel_name`;

  const [totals, days, loved, skipped, categories] = await Promise.all([
    query(
      `SELECT COALESCE(SUM(seconds_watched), 0) AS total_seconds, COUNT(*) AS total_sessions,
              COALESCE(SUM(is_completed), 0) AS completed, COALESCE(SUM(is_skipped), 0) AS skipped,
              COALESCE(SUM(seconds_watched < 10), 0) AS bounce,
              COALESCE(SUM(seconds_watched >= 10 AND seconds_watched < 60), 0) AS short,
              COALESCE(SUM(seconds_watched >= 60 AND seconds_watched < 300), 0) AS medium,
              COALESCE(SUM(seconds_watched >= 300), 0) AS deep
       FROM watch_events e WHERE ${where}`
    ).first<any>(),
    query(
      `SELECT date(e.event_at, '${tzOffsetMinutes} minutes') AS day, SUM(e.seconds_watched) AS seconds
       FROM watch_events e WHERE ${where} AND e.event_at >= ? GROUP BY day`,
      [iso(startOfToday - 6 * DAY_MS)]
    ).all<any>(),
    query(
      `SELECT ${videoColumns}, SUM(e.seconds_watched) AS total_seconds, COUNT(*) AS views,
              SUM(e.is_completed) AS completed_count, ROUND(SUM(e.is_completed) * 100.0 / COUNT(*)) AS completion_pct
       FROM watch_events e LEFT JOIN videos v ON v.id = e.video_id WHERE ${where}
       GROUP BY e.video_id ORDER BY views DESC, completed_count DESC, total_seconds DESC LIMIT 5`
    ).all<any>(),
    query(
      `SELECT ${videoColumns}, COUNT(*) AS skip_count, ROUND(AVG(e.seconds_watched), 1) AS avg_seconds
       FROM watch_events e LEFT JOIN videos v ON v.id = e.video_id WHERE ${where} AND e.is_skipped = 1
       GROUP BY e.video_id ORDER BY skip_count DESC LIMIT 5`
    ).all<any>(),
    query(
      `SELECT v.category_id, COALESCE(c.name, v.category_id) AS category_name, SUM(e.seconds_watched) AS total_seconds
       FROM watch_events e JOIN videos v ON v.id = e.video_id LEFT JOIN categories c ON c.id = v.category_id
       WHERE ${where} AND v.category_id IS NOT NULL
       GROUP BY v.category_id ORDER BY total_seconds DESC`
    ).all<any>(),
  ]);

  const totalSeconds = num(totals?.total_seconds);
  const sessions = num(totals?.total_sessions);
  const completed = num(totals?.completed);
  const skippedCount = num(totals?.skipped);
  const partial = Math.max(0, sessions - completed - skippedCount);
  const percent = (part: number, whole = sessions) => (whole > 0 ? Math.round((part / whole) * 100) : 0);
  const secondsByDay = new Map(days.results.map((row) => [String(row.day), num(row.seconds)]));

  const dailyBreakdown = Array.from({ length: 7 }, (_, i) => {
    const local = new Date(startOfToday + offsetMs - (6 - i) * DAY_MS);
    return {
      day_label: WEEKDAYS[local.getUTCDay()],
      date: `${local.getUTCMonth() + 1}/${local.getUTCDate()}`,
      seconds: secondsByDay.get(local.toISOString().slice(0, 10)) ?? 0,
    };
  });
  const withThumbnail = (row: any) => ({ ...row, thumbnail_url: `/api/assets/thumbs/${row.video_id}.webp` });
  const stage = (label: string, value: unknown, color_hex: number) => ({
    label,
    count: num(value),
    percentage: percent(num(value)),
    color_hex,
  });

  return {
    total_seconds: totalSeconds,
    today_seconds: dailyBreakdown[6].seconds,
    total_sessions: sessions,
    completed_count: completed,
    skipped_count: skippedCount,
    partial_count: partial,
    completion_rate: percent(completed),
    skip_rate: percent(skippedCount),
    partial_rate: percent(partial),
    unsynced_count: 0,
    retention_funnel: [
      stage('Immediate Bounce (< 10s)', totals?.bounce, 0xffff5e62),
      stage('Short Focus (10s – 60s)', totals?.short, 0xffffb300),
      stage('High Interest (1m – 5m)', totals?.medium, 0xff38bdf8),
      stage('Deep Engagement (5m+)', totals?.deep, 0xff10b981),
    ],
    daily_breakdown: dailyBreakdown,
    loved_videos: loved.results.map(withThumbnail),
    skipped_videos: skipped.results.map(withThumbnail),
    category_breakdown: categories.results.map((row) => ({
      ...row,
      percentage: percent(num(row.total_seconds), totalSeconds),
    })),
  };
}
