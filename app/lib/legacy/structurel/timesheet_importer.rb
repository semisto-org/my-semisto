module Legacy
  module Structurel
    # Structurel — `timesheet` (racine, + libellé de prestation pré-joint) →
    # `Timesheet` composé sur le bucket du projet porteur (patron
    # Conceptio::TimesheetImporter).
    #
    # RÉALITÉ DU SNAPSHOT (1094 lignes) :
    #   • projectable : Design::Project 711 — EXCLUES À L'EXTRACTION (duplicats
    #     exacts de design_project_timesheets déjà importées par Conceptio,
    #     #deduplicated) ; Academy::Training 61 + PoleProject 68 → le projet via
    #     LegacyRef ; NULL 254 → HQ (choix documenté : heures du collectif sans
    #     projet → visibles dans le Reporting du HQ ; pas d'unresolved, la FK
    #     est ABSENTE, pas en attente) ;
    #   • member_id : VARCHAR — jamais members.id ; slugs Notion (« eric-renaux »,
    #     « michael »), UUID opaques. Résolution déterministe MemberNameMatching
    #     (numérique / surcharge / slug unique), puis repli sur member_name
    #     (dénormalisé) ; échec → non résolu (loggé), arbitrage via la surcharge.
    #     Member sans User → non résolu (réparé au rejeu, healing).
    #
    # Colonnes legacy consommées :
    #   date                → Timesheet.worked_on
    #   hours               → Timesheet.hours
    #   mode                → Timesheet.billable (billed → true ; semos → false)
    #   details + description → Timesheet.description (concaténés)
    #   phase               → Timesheet.phase ; vide → service_type_label (le
    #                         type de prestation legacy, référentiel ❓ étape 8,
    #                         préservé en clair) ; les DEUX présents → phase
    #                         garde phase, libellé ajouté en fin de description
    #                         (« Prestation : X »)
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # `time_tracking_enabled` est forcé (idempotent) sur le porteur : les heures
    # doivent être visibles dans son Reporting (même choix que Conceptio).
    #
    # NON MAPPÉES (rapport de PR) : billed (facturé OUI/NON — billable ≠ billed,
    # pas de champ cible), travel_km, event_id (42 liens vers events — pas de
    # lien timesheet→ScheduleEntry cible, re-dérivable via LegacyRef),
    # member_name (dénormalisé, sert au repli), notion_* (panier Phase 11).
    class TimesheetImporter < BaseImporter
      include MemberNameMatching

      # `member_email_overrides` : le MEMBER-MAP validé (slug → email). Il n'était
      # branché QUE sur l'importeur d'actions — les heures n'avaient donc aucun
      # arbitrage d'homonymie, et « julie » (5 candidats, « Julien » compris) ou
      # « michael » (Brasseur vs Collignon) retombaient sur le créateur de l'import.
      def initialize(hub:, creator:, member_overrides: {}, member_email_overrides: {})
        @member_overrides = member_overrides.transform_keys(&:to_s)
        @member_email_overrides = member_email_overrides.transform_keys(&:to_s)
        super(hub: hub, creator: creator)
      end

      def legacy_table = "timesheets"
      def target_class = Timesheet

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = porteur(row)
        return nil unless project

        # Arbitrage Michael 2026-07-07 : les heures d'ex-collaborateurs Notion sans
        # fiche membre S'IMPORTENT (~600 h sinon absentes des totaux historiques),
        # attribuées au créateur d'import avec l'identifiant legacy tracé en tête
        # de description et dans le titre — réattribution manuelle possible.
        user = resolve_user(row)
        legacy_identifier = fallback_identifier(row) if user.nil?
        user ||= creator

        project.update!(time_tracking_enabled: true) unless project.time_tracking_enabled?
        Recording.compose!(
          bucket: project, creator: creator,
          recordable: Timesheet.new(
            user: user, worked_on: row[:date], hours: row[:hours],
            billable: row[:mode].to_s == "billed",
            description: traced_description(description(row), legacy_identifier), phase: phase(row),
            **timestamp_attributes(row)
          ),
          title: "#{legacy_identifier || user.full_name} — #{row[:hours]} h" # #1063 — registre : nom complet
        ).recordable
      end

      def porteur(row)
        return hq if row[:projectable_type].blank?
        resolve_porteur(row, type: row[:projectable_type], id: row[:projectable_id], fk_column: "projectable_id")
      end

      def resolve_user(row)
        member = member_from_identifier(row[:member_id])
        member ||= match_member_by_slug(row[:member_name].to_s.parameterize) if row[:member_name].present?
        member&.user
      end


      MARKER = /\A\[Membre legacy non rattaché : [^\]]*\]\n*/

      # Guérison au rejeu : une timesheet importée en fallback (marqueur en tête
      # de description) se ré-attribue dès que l'identifiant résout (surcharge
      # *_MEMBER_MAP ajoutée ou membre promu) — marqueur retiré, titre réparé.
      def after_import_row(timesheet, row, ref)
        return unless timesheet.description.to_s.match?(MARKER)
        user = resolve_user(row)
        return unless user

        timesheet.update!(user: user, description: timesheet.description.sub(MARKER, "").presence)
        timesheet.recording.update!(title: "#{user.full_name} — #{row[:hours]} h") # #1063 — registre : nom complet
      end

      def fallback_identifier(row)
        [ row[:member_name].presence, row[:member_id].presence ].compact.uniq.join(" / ")
      end

      def traced_description(base, legacy_identifier)
        return base unless legacy_identifier
        [ "[Membre legacy non rattaché : #{legacy_identifier}]", base ].compact.join("\n\n")
      end

      def phase(row)
        row[:phase].presence || row[:service_type_label].presence
      end

      def description(row)
        parts = [ row[:details], row[:description] ].map { |v| v.to_s.strip }.reject(&:blank?)
        if row[:phase].present? && row[:service_type_label].present?
          parts << "Prestation : #{row[:service_type_label]}"
        end
        parts.join("\n\n").presence
      end
    end
  end
end
