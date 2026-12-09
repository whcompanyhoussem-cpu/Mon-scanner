BEGIN;
SET LOCAL lock_timeout = '10s';
CREATE OR REPLACE FUNCTION public.hr_recruitment_confirm_v275(p_id bigint,p_actual date)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE r public.hr_recruitments_v275%ROWTYPE; e public.hr_employees%ROWTYPE; v_employee bigint;
BEGIN
 IF auth.uid() IS NULL OR public.hr_is_admin() IS DISTINCT FROM true THEN RAISE EXCEPTION 'Administrateur requis'; END IF;
 SELECT * INTO r FROM public.hr_recruitments_v275 WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR r.status<>'pending' THEN RAISE EXCEPTION 'Recrutement en attente requis'; END IF;
 IF p_actual IS NULL OR NOT isfinite(p_actual) THEN RAISE EXCEPTION 'Date de début valide requise'; END IF;
 IF r.employee_id IS NULL THEN
  v_employee:=public.hr_create_v262(r.full_name,p_actual,r.base_salary);
 ELSE
  SELECT * INTO e FROM public.hr_employees WHERE id=r.employee_id FOR UPDATE;
  IF NOT FOUND OR e.recruitment_pending_v276 IS DISTINCT FROM true OR e.departed_on IS NOT NULL OR e.recruitment_cancelled_at IS NOT NULL OR e.user_id IS NULL THEN RAISE EXCEPTION 'Fiche existante non vérifiable'; END IF;
  PERFORM 1 FROM auth.users WHERE id=e.user_id AND last_sign_in_at IS NULL AND banned_until>now() FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE user_id=e.user_id AND role='employee') OR EXISTS(SELECT 1 FROM public.employee_archive_v260_data WHERE user_id=e.user_id) THEN RAISE EXCEPTION 'Compte non vérifiable'; END IF;
  IF (SELECT count(*) FROM public.hr_salary_v262 WHERE employee_id=e.id)<>1 OR NOT EXISTS(SELECT 1 FROM public.hr_salary_v262 WHERE employee_id=e.id AND effective_month=date_trunc('month',e.hired_on)::date AND amount=e.base_salary) THEN RAISE EXCEPTION 'Historique salarial à vérifier'; END IF;
  UPDATE public.hr_employees SET hired_on=p_actual,recruitment_pending_v276=false WHERE id=e.id;
  UPDATE public.hr_salary_v262 SET effective_month=date_trunc('month',p_actual)::date WHERE employee_id=e.id;
  UPDATE auth.users SET banned_until=NULL WHERE id=e.user_id;
  v_employee:=e.id;
 END IF;
 UPDATE public.hr_recruitments_v275 SET status='confirmed',actual_on=p_actual,employee_id=v_employee,decided_at=now(),decided_by=auth.uid() WHERE id=p_id;
 RETURN v_employee;
END; $$;

-- Existing V27.6 guards are retained and extended for early account access.
CREATE OR REPLACE FUNCTION public.hr_guard_recruitment_v274()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
 e public.hr_employees%ROWTYPE;
 start_day date;
 today date := (now() AT TIME ZONE 'Africa/Tunis')::date;
 event_day date;
BEGIN
 SELECT * INTO e FROM public.hr_employees WHERE id=NEW.employee_id FOR UPDATE;
 IF NOT FOUND OR e.recruitment_cancelled_at IS NOT NULL OR e.recruitment_pending_v276 THEN
  RAISE EXCEPTION 'Recrutement en attente, annulé ou fiche introuvable';
 END IF;
 start_day := coalesce(e.hired_on,(e.created_at AT TIME ZONE 'Africa/Tunis')::date);
 -- Salary rates can be configured before the start; they are not payments.
 IF TG_TABLE_NAME='hr_salary_v262' THEN RETURN NEW; END IF;
 IF TG_TABLE_NAME='hr_payslips' THEN
  IF start_day>today OR (NEW.month+interval '1 month')::date<=start_day
     OR (e.departed_on IS NOT NULL AND NEW.month>e.departed_on) THEN
   RAISE EXCEPTION 'Paie hors période de recrutement';
  END IF;
  RETURN NEW;
 END IF;
 IF TG_TABLE_NAME='hr_attendance' THEN
  event_day := (NEW.requested_at AT TIME ZONE 'Africa/Tunis')::date;
 ELSIF TG_TABLE_NAME='hr_register_v262' THEN event_day := NEW.day;
 ELSIF TG_TABLE_NAME='hr_advances' THEN event_day := NEW.advanced_on;
 ELSIF TG_TABLE_NAME='hr_absences' THEN event_day := NEW.absence_on;
 ELSE RAISE EXCEPTION 'Table RH inattendue';
 END IF;
 IF start_day>today OR event_day IS NULL OR event_day<start_day THEN
  RAISE EXCEPTION 'Le travail commence le % : opération RH indisponible avant cette date',start_day;
 END IF;
 RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.hr_guard_recruitment_v274() FROM PUBLIC,anon,authenticated;

-- Cover the older user-ID based attendance and salary tables as well.
CREATE OR REPLACE FUNCTION public.hr_guard_legacy_start_v277()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE e public.hr_employees%ROWTYPE; uid uuid; event_day date; start_day date;
BEGIN
 IF TG_TABLE_NAME='hr_days_v257' THEN uid:=NEW.user_id; event_day:=NEW.day;
 ELSIF TG_TABLE_NAME='salaries' THEN uid:=NEW.employee_id; event_day:=NEW.salary_month;
 ELSE RAISE EXCEPTION 'Table RH inattendue'; END IF;
 SELECT * INTO e FROM public.hr_employees WHERE user_id=uid FOR UPDATE;
 IF NOT FOUND THEN RETURN NEW; END IF;
 start_day:=coalesce(e.hired_on,(e.created_at AT TIME ZONE 'Africa/Tunis')::date);
 IF e.recruitment_pending_v276 OR e.recruitment_cancelled_at IS NOT NULL
 OR start_day>(now() AT TIME ZONE 'Africa/Tunis')::date OR event_day IS NULL
 OR (TG_TABLE_NAME='hr_days_v257' AND event_day<start_day)
 OR (TG_TABLE_NAME='salaries' AND (event_day+interval '1 month')::date<=start_day) THEN
  RAISE EXCEPTION 'Opération RH hors période de travail : début %',start_day;
 END IF;
 RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.hr_guard_legacy_start_v277() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS hr_guard_legacy_start_v277 ON public.hr_days_v257;
CREATE TRIGGER hr_guard_legacy_start_v277 BEFORE INSERT OR UPDATE ON public.hr_days_v257
FOR EACH ROW EXECUTE FUNCTION public.hr_guard_legacy_start_v277();
DROP TRIGGER IF EXISTS hr_guard_legacy_start_v277 ON public.salaries;
CREATE TRIGGER hr_guard_legacy_start_v277 BEFORE INSERT OR UPDATE ON public.salaries
FOR EACH ROW EXECUTE FUNCTION public.hr_guard_legacy_start_v277();
COMMIT;
SELECT 'V27.7 : installation SQL terminée' AS resultat;
