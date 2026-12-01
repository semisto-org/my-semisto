module Legacy
  module Conceptio
    # Phase 7b — `design/project_timesheet` → `Timesheet` (recordable).
    #
    # Une ligne d'heures = un Timesheet composé sur le bucket du projet design
    # (sans parent), exactement comme TimesheetsController.
    #
    # Colonnes legacy consommées :
    #   date            → Timesheet.worked_on
    #   hours           → Timesheet.hours
    #   mode            → Timesheet.billable (billed → true ; semos → false —
    #                     heures payées en semos, pas facturables en €)
    #   details + notes → Timesheet.description (concaténés si les deux)
    #   phase           → Timesheet.phase (chaîne libre : Design, Offre…)
    #   member_id       → Timesheet.user (résolution ci-dessous, FK requise)
    #
    # RÉSOLUTION DU USER — réalité du snapshot : design_project_timesheets.member_id
    # n'est JAMAIS members.id ; c'est un slug Notion (« eric-renaux », « julie »,
    # « michael ») ou un UUID Notion opaque (54 lignes). L'ancienne app elle-même
    # ne fait jamais la jointure (groupby d'affichage). Résolution DÉTERMINISTE :
    #   1. member_id numérique → LegacyRef("members") (chemin nominal, futur-proof) ;
    #   2. surcharge explicite (member_overrides, slug/uuid → id legacy members —
    #      alimentée par CONCEPTIO_MEMBER_MAP au run réel) → LegacyRef("members") ;
    #   3. slug → rapprochement par nom sur les Member : slug complet du nom
    #      (ordre des mots libre : « bellini-teresa » ↔ « Teresa Bellini ») ou
    #      PRÉFIXE UNIQUE (« anne-g » → « Anne Lemercier ») ; ambigu (« michael »
    #      → Brasseur ET Collignon) ou introuvable → non résolu (loggé), arbitrage via
    #      la surcharge.
    #   Member résolu mais sans User → non résolu (réparé au rejeu, comme l'équipe).
    #
    # NON MAPPÉES (rapport de PR) : billed (facturé OUI/NON — pas de champ ;
    # billable ≠ billed), member_name (dénormalisé), travel_km, service_type_id
    # (référentiel timesheet_service_types, ❓ étape 8), training_id (0 ligne au
    # snapshot), notion_*. rate : pas de colonne legacy (designer_rate vit sur le
    # projet, non mappé) → Timesheet.rate_cents laissé vide.
    class TimesheetImporter < BaseImporter
      # `member_email_overrides` : le MEMBER-MAP validé (slug → email). Sa chaîne
      # ne l'avait pas du tout — un identifiant Notion opaque ne peut se résoudre
      # QUE par arbitrage explicite, aucun rapprochement de nom ne le sauvera.
      def initialize(hub:, creator:, member_overrides: {}, member_email_overrides: {})
        @member_overrides = member_overrides.transform_keys(&:to_s)
        @member_email_overrides = member_email_overrides.transform_keys(&:to_s)
        @slug_cache = {}
        super(hub: hub, creator: creator)
      end

      def legacy_table = "design_project_timesheets"
      def target_class = Timesheet

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        # Arbitrage Michael 2026-07-07 : les heures d'ex-collaborateurs Notion sans
        # fiche membre S'IMPORTENT (~600 h sinon absentes des totaux historiques),
        # attribuées au créateur d'import avec l'identifiant legacy tracé en tête
        # de description et dans le titre — réattribution manuelle possible.
        user = resolve_user(row)
        legacy_identifier = row[:member_id].presence if user.nil?
        user ||= creator

        Recording.compose!(
          bucket: project, creator: creator,
          recordable: Timesheet.new(
            user: user, worked_on: row[:date], hours: row[:hours],
            billable: row[:mode].to_s == "billed",
            description: traced_description(description(row), legacy_identifier), phase: row[:phase].presence,
            **timestamp_attributes(row)
          ),
          title: "#{legacy_identifier || user.full_name} — #{row[:hours]} h" # #1063 — registre : nom complet
        ).recordable
      end

      def description(row)
        [ row[:details], row[:notes] ].map { |v| v.to_s.strip }.reject(&:blank?).join("\n\n").presence
      end

      def resolve_user(row)
        resolve_member(row)&.user
      end


      MARKER = /\A\[Membre legacy non rattaché : [^\]]*\]\n*/

      # Guérison au rejeu : une timesheet importée en fallback (marqueur en tête
      # de description) se ré-attribue dès que l'identifiant résout (surcharge
      # *_MEMBER_MAP ajoutée ou membre promu) — marqueur retiré, titre réparé,
      # et la ref non résolue de CETTE ligne purgée du ledger. La purge court
      # même sans marqueur (ligne déjà guérie à un run précédent) : le sweep
      # générique ne sait pas résoudre un slug via la map, sans elle une ligne
      # guérie resterait « non résolue » pour toujours — attrapé au run prod v3.
      def after_import_row(timesheet, row, ref)
        user = resolve_user(row)
        return unless user

        if timesheet.description.to_s.match?(MARKER)
          timesheet.update!(user: user, description: timesheet.description.sub(MARKER, "").presence)
          timesheet.recording.update!(title: "#{user.full_name} — #{row[:hours]} h") # #1063 — registre : nom complet
        end
        LegacyUnresolvedRef.where(from_table: legacy_table, from_legacy_id: row.fetch(:id).to_s,
                                  fk_column: "member_id").destroy_all
      end

      def traced_description(base, legacy_identifier)
        return base unless legacy_identifier
        [ "[Membre legacy non rattaché : #{legacy_identifier}]", base ].compact.join("\n\n")
      end

      def resolve_member(row)
        raw = row[:member_id].to_s.strip
        return nil if raw.blank?

        if raw.match?(/\A\d+\z/) || @member_overrides.key?(raw)
          legacy_id = @member_overrides.fetch(raw, raw)
          return resolve!(row, fk_column: "member_id", legacy_table: "members", legacy_id: legacy_id)
        end

        # Arbitrage explicite par email — AVANT le rapprochement de nom, qui rend
        # `nil` dès qu'il hésite. C'est le seul chemin pour un UUID Notion opaque.
        if (email = @member_email_overrides[raw] || @member_email_overrides[raw.parameterize]).present?
          member = Member.find_by(email: email)
          return member if member
        end

        match_member_by_slug(raw) ||
          (unresolved!(row, fk_column: "member_id", target_table: "members", target_legacy_id: raw) && nil)
      end

      # Rapprochement par nom, déterministe et mémoïsé : UN SEUL Member candidat
      # sinon rien (jamais de tie-break deviné — l'identité de 6 ans d'heures ne
      # se joue pas à pile ou face).
      def match_member_by_slug(slug)
        @slug_cache.fetch(slug) do
          tokens = slug.split("-").sort
          matches = Member.all.select do |m|
            full = m.name.to_s.parameterize
            full == slug || full.split("-").sort == tokens || full.start_with?(slug)
          end
          @slug_cache[slug] = (matches.size == 1 ? matches.first : nil)
        end
      end
    end
  end
end
