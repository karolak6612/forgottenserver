-- SQLite schema for the offline TFS distribution.
-- Keep this file in sync with schema.sql.
-- The current database version is stored in server_config.db_version.

CREATE TABLE IF NOT EXISTS `accounts` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `name` VARCHAR(32) NOT NULL,
  `password` CHAR(40) NOT NULL,
  `secret` CHAR(16) DEFAULT NULL,
  `type` INTEGER NOT NULL DEFAULT 1,
  `premium_ends_at` INTEGER NOT NULL DEFAULT 0,
  `email` VARCHAR(255) NOT NULL DEFAULT '',
  `creation` INTEGER NOT NULL DEFAULT 0,
  UNIQUE (`name`)
);

CREATE TABLE IF NOT EXISTS `players` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `group_id` INTEGER NOT NULL DEFAULT 1,
  `account_id` INTEGER NOT NULL DEFAULT 0,
  `level` INTEGER NOT NULL DEFAULT 1,
  `vocation` INTEGER NOT NULL DEFAULT 0,
  `health` INTEGER NOT NULL DEFAULT 150,
  `healthmax` INTEGER NOT NULL DEFAULT 150,
  `experience` INTEGER NOT NULL DEFAULT 0,
  `lookbody` INTEGER NOT NULL DEFAULT 0,
  `lookfeet` INTEGER NOT NULL DEFAULT 0,
  `lookhead` INTEGER NOT NULL DEFAULT 0,
  `looklegs` INTEGER NOT NULL DEFAULT 0,
  `looktype` INTEGER NOT NULL DEFAULT 136,
  `lookaddons` INTEGER NOT NULL DEFAULT 0,
  `lookmount` INTEGER NOT NULL DEFAULT 0,
  `lookmounthead` INTEGER NOT NULL DEFAULT 0,
  `lookmountbody` INTEGER NOT NULL DEFAULT 0,
  `lookmountlegs` INTEGER NOT NULL DEFAULT 0,
  `lookmountfeet` INTEGER NOT NULL DEFAULT 0,
  `currentmount` INTEGER NOT NULL DEFAULT 0,
  `randomizemount` INTEGER NOT NULL DEFAULT 0,
  `direction` INTEGER NOT NULL DEFAULT 2,
  `maglevel` INTEGER NOT NULL DEFAULT 0,
  `mana` INTEGER NOT NULL DEFAULT 0,
  `manamax` INTEGER NOT NULL DEFAULT 0,
  `manaspent` INTEGER NOT NULL DEFAULT 0,
  `soul` INTEGER NOT NULL DEFAULT 0,
  `town_id` INTEGER NOT NULL DEFAULT 1,
  `posx` INTEGER NOT NULL DEFAULT 0,
  `posy` INTEGER NOT NULL DEFAULT 0,
  `posz` INTEGER NOT NULL DEFAULT 0,
  `conditions` BLOB DEFAULT NULL,
  `cap` INTEGER NOT NULL DEFAULT 400,
  `sex` INTEGER NOT NULL DEFAULT 0,
  `lastlogin` INTEGER NOT NULL DEFAULT 0,
  `lastip` BLOB NOT NULL DEFAULT X'00000000',
  `save` INTEGER NOT NULL DEFAULT 1,
  `skull` INTEGER NOT NULL DEFAULT 0,
  `skulltime` INTEGER NOT NULL DEFAULT 0,
  `lastlogout` INTEGER NOT NULL DEFAULT 0,
  `blessings` INTEGER NOT NULL DEFAULT 0,
  `onlinetime` INTEGER NOT NULL DEFAULT 0,
  `deletion` INTEGER NOT NULL DEFAULT 0,
  `balance` INTEGER NOT NULL DEFAULT 0,
  `offlinetraining_time` INTEGER NOT NULL DEFAULT 43200,
  `offlinetraining_skill` INTEGER NOT NULL DEFAULT -1,
  `stamina` INTEGER NOT NULL DEFAULT 2520,
  `skill_fist` INTEGER NOT NULL DEFAULT 10,
  `skill_fist_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_club` INTEGER NOT NULL DEFAULT 10,
  `skill_club_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_sword` INTEGER NOT NULL DEFAULT 10,
  `skill_sword_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_axe` INTEGER NOT NULL DEFAULT 10,
  `skill_axe_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_dist` INTEGER NOT NULL DEFAULT 10,
  `skill_dist_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_shielding` INTEGER NOT NULL DEFAULT 10,
  `skill_shielding_tries` INTEGER NOT NULL DEFAULT 0,
  `skill_fishing` INTEGER NOT NULL DEFAULT 10,
  `skill_fishing_tries` INTEGER NOT NULL DEFAULT 0,
  UNIQUE (`name`),
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS `players_vocation_idx` ON `players` (`vocation`);

CREATE TABLE IF NOT EXISTS `account_bans` (
  `account_id` INTEGER NOT NULL,
  `reason` VARCHAR(255) NOT NULL,
  `banned_at` INTEGER NOT NULL,
  `expires_at` INTEGER NOT NULL,
  `banned_by` INTEGER NOT NULL,
  PRIMARY KEY (`account_id`),
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  FOREIGN KEY (`banned_by`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `account_ban_history` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `account_id` INTEGER NOT NULL,
  `reason` VARCHAR(255) NOT NULL,
  `banned_at` INTEGER NOT NULL,
  `expired_at` INTEGER NOT NULL,
  `banned_by` INTEGER NOT NULL,
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  FOREIGN KEY (`banned_by`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `account_storage` (
  `account_id` INTEGER NOT NULL,
  `key` INTEGER NOT NULL,
  `value` INTEGER NOT NULL,
  PRIMARY KEY (`account_id`, `key`),
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `ip_bans` (
  `ip` BLOB NOT NULL,
  `reason` VARCHAR(255) NOT NULL,
  `banned_at` INTEGER NOT NULL,
  `expires_at` INTEGER NOT NULL,
  `banned_by` INTEGER NOT NULL,
  PRIMARY KEY (`ip`),
  FOREIGN KEY (`banned_by`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_namelocks` (
  `player_id` INTEGER NOT NULL,
  `reason` VARCHAR(255) NOT NULL,
  `namelocked_at` INTEGER NOT NULL,
  `namelocked_by` INTEGER NOT NULL,
  PRIMARY KEY (`player_id`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  FOREIGN KEY (`namelocked_by`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `account_viplist` (
  `account_id` INTEGER NOT NULL,
  `player_id` INTEGER NOT NULL,
  `description` VARCHAR(128) NOT NULL DEFAULT '',
  `icon` INTEGER NOT NULL DEFAULT 0,
  `notify` INTEGER NOT NULL DEFAULT 0,
  UNIQUE (`account_id`, `player_id`),
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `guilds` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `ownerid` INTEGER NOT NULL,
  `creationdata` INTEGER NOT NULL,
  `motd` VARCHAR(255) NOT NULL DEFAULT '',
  UNIQUE (`name`),
  UNIQUE (`ownerid`),
  FOREIGN KEY (`ownerid`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `guild_invites` (
  `player_id` INTEGER NOT NULL DEFAULT 0,
  `guild_id` INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (`player_id`, `guild_id`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE,
  FOREIGN KEY (`guild_id`) REFERENCES `guilds` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `guild_ranks` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `guild_id` INTEGER NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `level` INTEGER NOT NULL,
  FOREIGN KEY (`guild_id`) REFERENCES `guilds` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `guild_membership` (
  `player_id` INTEGER NOT NULL,
  `guild_id` INTEGER NOT NULL,
  `rank_id` INTEGER NOT NULL,
  `nick` VARCHAR(15) NOT NULL DEFAULT '',
  PRIMARY KEY (`player_id`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  FOREIGN KEY (`guild_id`) REFERENCES `guilds` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  FOREIGN KEY (`rank_id`) REFERENCES `guild_ranks` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `guild_wars` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `guild1` INTEGER NOT NULL DEFAULT 0,
  `guild2` INTEGER NOT NULL DEFAULT 0,
  `name1` VARCHAR(255) NOT NULL,
  `name2` VARCHAR(255) NOT NULL,
  `status` INTEGER NOT NULL DEFAULT 0,
  `started` INTEGER NOT NULL DEFAULT 0,
  `ended` INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS `guild_wars_guild1_idx` ON `guild_wars` (`guild1`);
CREATE INDEX IF NOT EXISTS `guild_wars_guild2_idx` ON `guild_wars` (`guild2`);

CREATE TABLE IF NOT EXISTS `guildwar_kills` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `killer` VARCHAR(50) NOT NULL,
  `target` VARCHAR(50) NOT NULL,
  `killerguild` INTEGER NOT NULL DEFAULT 0,
  `targetguild` INTEGER NOT NULL DEFAULT 0,
  `warid` INTEGER NOT NULL DEFAULT 0,
  `time` INTEGER NOT NULL,
  FOREIGN KEY (`warid`) REFERENCES `guild_wars` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `houses` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `owner` INTEGER NOT NULL,
  `paid` INTEGER NOT NULL DEFAULT 0,
  `warnings` INTEGER NOT NULL DEFAULT 0,
  `name` VARCHAR(255) NOT NULL,
  `rent` INTEGER NOT NULL DEFAULT 0,
  `town_id` INTEGER NOT NULL DEFAULT 0,
  `bid` INTEGER NOT NULL DEFAULT 0,
  `bid_end` INTEGER NOT NULL DEFAULT 0,
  `last_bid` INTEGER NOT NULL DEFAULT 0,
  `highest_bidder` INTEGER NOT NULL DEFAULT 0,
  `size` INTEGER NOT NULL DEFAULT 0,
  `beds` INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS `houses_owner_idx` ON `houses` (`owner`);
CREATE INDEX IF NOT EXISTS `houses_town_id_idx` ON `houses` (`town_id`);

CREATE TABLE IF NOT EXISTS `house_lists` (
  `house_id` INTEGER NOT NULL,
  `listid` INTEGER NOT NULL,
  `list` TEXT NOT NULL,
  FOREIGN KEY (`house_id`) REFERENCES `houses` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `market_history` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `player_id` INTEGER NOT NULL,
  `sale` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL,
  `amount` INTEGER NOT NULL,
  `price` INTEGER NOT NULL DEFAULT 0,
  `expires_at` INTEGER NOT NULL,
  `inserted` INTEGER NOT NULL,
  `state` INTEGER NOT NULL,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS `market_history_player_sale_idx` ON `market_history` (`player_id`, `sale`);

CREATE TABLE IF NOT EXISTS `market_offers` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `player_id` INTEGER NOT NULL,
  `sale` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL,
  `amount` INTEGER NOT NULL,
  `created` INTEGER NOT NULL,
  `anonymous` INTEGER NOT NULL DEFAULT 0,
  `price` INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS `market_offers_sale_itemtype_idx` ON `market_offers` (`sale`, `itemtype`);
CREATE INDEX IF NOT EXISTS `market_offers_created_idx` ON `market_offers` (`created`);

CREATE TABLE IF NOT EXISTS `players_online` (
  `player_id` INTEGER NOT NULL,
  PRIMARY KEY (`player_id`)
);

CREATE TABLE IF NOT EXISTS `player_deaths` (
  `player_id` INTEGER NOT NULL,
  `time` INTEGER NOT NULL DEFAULT 0,
  `level` INTEGER NOT NULL DEFAULT 1,
  `killed_by` VARCHAR(255) NOT NULL,
  `is_player` INTEGER NOT NULL DEFAULT 1,
  `mostdamage_by` VARCHAR(100) NOT NULL,
  `mostdamage_is_player` INTEGER NOT NULL DEFAULT 0,
  `unjustified` INTEGER NOT NULL DEFAULT 0,
  `mostdamage_unjustified` INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS `player_deaths_killed_by_idx` ON `player_deaths` (`killed_by`);
CREATE INDEX IF NOT EXISTS `player_deaths_mostdamage_by_idx` ON `player_deaths` (`mostdamage_by`);

CREATE TABLE IF NOT EXISTS `player_depotitems` (
  `player_id` INTEGER NOT NULL,
  `sid` INTEGER NOT NULL,
  `pid` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL,
  `count` INTEGER NOT NULL DEFAULT 0,
  `attributes` BLOB NOT NULL,
  UNIQUE (`player_id`, `sid`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_inboxitems` (
  `player_id` INTEGER NOT NULL,
  `sid` INTEGER NOT NULL,
  `pid` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL,
  `count` INTEGER NOT NULL DEFAULT 0,
  `attributes` BLOB NOT NULL,
  UNIQUE (`player_id`, `sid`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_storeinboxitems` (
  `player_id` INTEGER NOT NULL,
  `sid` INTEGER NOT NULL,
  `pid` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL,
  `count` INTEGER NOT NULL DEFAULT 0,
  `attributes` BLOB NOT NULL,
  UNIQUE (`player_id`, `sid`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_items` (
  `player_id` INTEGER NOT NULL DEFAULT 0,
  `pid` INTEGER NOT NULL DEFAULT 0,
  `sid` INTEGER NOT NULL DEFAULT 0,
  `itemtype` INTEGER NOT NULL DEFAULT 0,
  `count` INTEGER NOT NULL DEFAULT 0,
  `attributes` BLOB NOT NULL,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS `player_items_sid_idx` ON `player_items` (`sid`);

CREATE TABLE IF NOT EXISTS `player_spells` (
  `player_id` INTEGER NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_storage` (
  `player_id` INTEGER NOT NULL DEFAULT 0,
  `key` INTEGER NOT NULL DEFAULT 0,
  `value` INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (`player_id`, `key`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_outfits` (
  `player_id` INTEGER NOT NULL DEFAULT 0,
  `outfit_id` INTEGER NOT NULL DEFAULT 0,
  `addons` INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (`player_id`, `outfit_id`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `player_mounts` (
  `player_id` INTEGER NOT NULL DEFAULT 0,
  `mount_id` INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (`player_id`, `mount_id`),
  FOREIGN KEY (`player_id`) REFERENCES `players` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `server_config` (
  `config` VARCHAR(50) NOT NULL,
  `value` VARCHAR(256) NOT NULL DEFAULT '',
  PRIMARY KEY (`config`)
);

CREATE TABLE IF NOT EXISTS `sessions` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `token` BLOB NOT NULL,
  `account_id` INTEGER NOT NULL,
  `ip` BLOB NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `expired_at` TIMESTAMP NULL DEFAULT NULL,
  UNIQUE (`token`),
  FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `tile_store` (
  `house_id` INTEGER NOT NULL,
  `data` BLOB NOT NULL,
  FOREIGN KEY (`house_id`) REFERENCES `houses` (`id`) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS `towns` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `posx` INTEGER NOT NULL DEFAULT 0,
  `posy` INTEGER NOT NULL DEFAULT 0,
  `posz` INTEGER NOT NULL DEFAULT 0,
  UNIQUE (`name`)
);

INSERT OR IGNORE INTO `server_config` (`config`, `value`) VALUES ('db_version', '37'), ('players_record', '0');

CREATE TRIGGER IF NOT EXISTS `ondelete_players`
BEFORE DELETE ON `players`
FOR EACH ROW
BEGIN
  UPDATE `houses` SET `owner` = 0 WHERE `owner` = OLD.`id`;
END;

CREATE TRIGGER IF NOT EXISTS `oncreate_guilds`
AFTER INSERT ON `guilds`
FOR EACH ROW
BEGIN
  INSERT INTO `guild_ranks` (`name`, `level`, `guild_id`) VALUES ('the Leader', 3, NEW.`id`);
  INSERT INTO `guild_ranks` (`name`, `level`, `guild_id`) VALUES ('a Vice-Leader', 2, NEW.`id`);
  INSERT INTO `guild_ranks` (`name`, `level`, `guild_id`) VALUES ('a Member', 1, NEW.`id`);
END;
