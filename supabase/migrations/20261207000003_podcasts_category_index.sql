-- Add index on podcasts.category for fast category filtering
CREATE INDEX IF NOT EXISTS idx_podcasts_category
    ON public.podcasts(category);
