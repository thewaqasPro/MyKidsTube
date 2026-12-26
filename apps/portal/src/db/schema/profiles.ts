import { sqliteTable, text, integer, primaryKey } from 'drizzle-orm/sqlite-core';
import { videos } from './catalog';

export const families = sqliteTable('families', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  /** Legacy plain-text PIN, blanked once pinHash is set. */
  parentPin: text('parent_pin'),
  pinHash: text('pin_hash'),
  ownerUserId: text('owner_user_id'),
  createdAt: text('created_at').notNull(),
});

export const familySettings = sqliteTable('family_settings', {
  familyId: text('family_id')
    .primaryKey()
    .references(() => families.id, { onDelete: 'cascade' }),
  dailyLimitMinutes: integer('daily_limit_minutes').notNull().default(60),
  autoplayEnabled: integer('autoplay_enabled').notNull().default(1),
  skipIntroLongVideos: integer('skip_intro_long_videos').notNull().default(1),
  skipIntroShorts: integer('skip_intro_shorts').notNull().default(0),
  skipIntroSeconds: integer('skip_intro_seconds').notNull().default(5),
  remotePaused: integer('remote_paused').notNull().default(0),
  remoteLockMessage: text('remote_lock_message').default(''),
  multiProfilesEnabled: integer('multi_profiles_enabled').notNull().default(0),
  playerSidebarEnabled: integer('player_sidebar_enabled').notNull().default(0),
  bedtimeStart: text('bedtime_start'),
  bedtimeEnd: text('bedtime_end'),
  pinResetAt: text('pin_reset_at'),
  syncVersion: integer('sync_version').notNull().default(1),
  updatedAt: text('updated_at').notNull(),
});

export const childProfiles = sqliteTable('child_profiles', {
  id: text('id').primaryKey(),
  familyId: text('family_id')
    .notNull()
    .references(() => families.id),
  name: text('name').notNull(),
  avatarIcon: text('avatar_icon').default('bear'),
  ageBracket: text('age_bracket').default('all'),
  dailyLimitMinutes: integer('daily_limit_minutes'),
  bedtimeStart: text('bedtime_start'),
  bedtimeEnd: text('bedtime_end'),
  remotePaused: integer('remote_paused').notNull().default(0),
  createdAt: text('created_at').notNull(),
});

export const profileVideoAssignments = sqliteTable(
  'profile_video_assignments',
  {
    profileId: text('profile_id')
      .notNull()
      .references(() => childProfiles.id),
    videoId: text('video_id')
      .notNull()
      .references(() => videos.id),
    categoryId: text('category_id').notNull(),
    createdAt: text('created_at').notNull(),
  },
  (table) => [
    primaryKey({ columns: [table.profileId, table.videoId] }),
  ]
);

export const deviceProfileLinks = sqliteTable(
  'device_profile_links',
  {
    deviceId: text('device_id').notNull(),
    profileId: text('profile_id')
      .notNull()
      .references(() => childProfiles.id, { onDelete: 'cascade' }),
    isActive: integer('is_active').default(0),
    lastSwitchedAt: text('last_switched_at').notNull(),
  },
  (table) => [
    primaryKey({ columns: [table.deviceId, table.profileId] }),
  ]
);
