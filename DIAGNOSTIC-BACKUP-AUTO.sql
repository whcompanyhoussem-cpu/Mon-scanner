-- Lecture seule; ne renvoie aucune donnée de sauvegarde.
WITH s AS (SELECT msp_auto_v268.snapshot()::jsonb AS j) SELECT (SELECT count(*) FROM jsonb_object_keys(j->'tables')) AS tables FROM s;
