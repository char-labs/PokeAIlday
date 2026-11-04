CREATE FUNCTION reject_published_wild_ruleset_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.category = 'wild-pokemon' THEN
        RAISE EXCEPTION 'Published wild rulesets are immutable; insert a new version';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

CREATE TRIGGER immutable_wild_rulesets BEFORE UPDATE OR DELETE ON rulesets
FOR EACH ROW EXECUTE FUNCTION reject_published_wild_ruleset_mutation();
