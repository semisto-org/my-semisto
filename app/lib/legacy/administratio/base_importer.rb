module Legacy
  module Administratio
    # Étape 8 — base commune des sous-importeurs finances (Administratio). Les
    # cibles (CashAccount, Transaction, Expense, Revenue) sont des référentiels
    # hub-scopés, PAS des recordables : la branche par défaut de Legacy::Importer
    # (`target_class.new(attrs).save!`) suffit — aucune composition spine.
    #
    # On hérite de Legacy::Importer pour TOUS ses invariants : idempotence
    # (find-by-LegacyRef d'abord), enrich (ne remplit que les champs vides),
    # resolve!/unresolved! (FK cross-domaine via LegacyRef, jamais perdues),
    # skip-and-log (ligne invalide journalisée, jamais bloquante), timestamps
    # legacy posés à la création. Cette base ajoute les résolutions propres au
    # domaine finances : contacts, pôles (mapping d'enum, pas un domaine legacy)
    # et projectable polymorphe (Academy::Training / Design::Project / PoleProject).
    class BaseImporter < Legacy::Importer
      # Clé pôle legacy (expenses.poles / revenues.pole) → Pole.canonical_key.
      # Legacy expenses : lab design academy nursery · revenues : academy
      # design_studio nursery roots shop. Seules les clés à équivalent canonique
      # sont mappées ; le reste (lab/roots/shop — 1 ligne « lab » au snapshot
      # 2026-07-06) est compté non-mappé, jamais deviné.
      POLE_KEYS = {
        "academy"       => "academy",
        "design"        => "design_lab",
        "design_studio" => "design_lab",
        "nursery"       => "nursery",
        "lab"           => "design_lab" # arbitrage Michael 2026-07-06 (1 dépense au snapshot)
      }.freeze

      # projectable_type legacy → table legacy à résoudre via LegacyRef.
      # pole_projects n'est PAS encore importé → unresolved! (pattern voulu,
      # réparé au rejeu une fois le domaine arrivé). Academy::TrainingRegistration
      # (1 recette au snapshot) résout le Participant puis remonte à son
      # projet-bucket (le rattachement le plus fidèle qu'offre la cible).
      PROJECTABLE_TABLES = {
        "Academy::Training"             => "academy_trainings",
        "Design::Project"               => "design_projects",
        "PoleProject"                   => "pole_projects",
        "Academy::TrainingRegistration" => "academy_training_registrations"
      }.freeze

      # Pôles legacy sans équivalent canonique OU sans Pole créé dans le hub :
      # comptés par run (diagnostic), réparés au rejeu via `.compact` + enrich.
      attr_reader :poles_unmapped

      def initialize(hub:)
        @hub = hub
        @poles_unmapped = 0
        super()
      end

      private

      attr_reader :hub

      # Montant legacy (euros, numeric/string) → cents EXACTS via BigDecimal —
      # jamais de float persistant (règle dure du run réel).
      def cents(value)
        return nil if value.blank?
        (BigDecimal(value.to_s) * 100).round
      end

      def positive?(value)
        value.present? && BigDecimal(value.to_s).positive?
      end

      # Contact CRM (Phase 6a) via LegacyRef "contacts" — absent → nil (aucun
      # log) ; pas encore importé → LegacyUnresolvedRef + réparé au rejeu.
      def resolve_contact(row, fk_column)
        resolve!(row, fk_column: fk_column.to_s, legacy_table: "contacts", legacy_id: row[fk_column])
      end

      # Pôle du hub par canonical_key. Ce n'est PAS un domaine importé (les pôles
      # legacy sont un enum, aucune table) : pas de LegacyUnresolvedRef — un pôle
      # non mappé/absent est compté et loggé, et `.compact` côté attributes laisse
      # le champ vide, réparable au rejeu (enrich) si le pôle apparaît.
      def resolve_pole(key)
        return nil if key.blank?
        canonical = POLE_KEYS[key.to_s]
        pole = canonical && hub.poles.find_by(canonical_key: canonical)
        if pole.nil?
          @poles_unmapped += 1
          Rails.logger.warn("[Legacy::Administratio] pôle legacy « #{key} » sans Pole cible dans le hub #{hub.slug}")
        end
        pole
      end

      # projectable legacy polymorphe → Project cible via LegacyRef. Type inconnu
      # → nil + warn (jamais deviné). Domaine pas encore importé → unresolved!
      # (loggé, réparé au rejeu).
      def resolve_projectable(row, type:, legacy_id:, fk_column: "projectable_id")
        return nil if type.blank?
        table = PROJECTABLE_TABLES[type.to_s]
        if table.nil?
          Rails.logger.warn("[Legacy::Administratio] projectable_type legacy inattendu : #{type}")
          return nil
        end
        project_from(resolve!(row, fk_column: fk_column, legacy_table: table, legacy_id: legacy_id))
      end

      # La FK projet de la cible pointe un Project. Un Participant (inscription
      # Academy) remonte à son projet-bucket ; toute autre cible est ignorée.
      def project_from(record)
        case record
        when Project then record
        when Participant then record.recording.bucket
        end
      end

      # expenses.poles est un varchar[] Postgres : tableau Ruby (adapter typé) ou
      # chaîne "{academy}" (pass-through) selon le chemin — on gère les deux.
      def first_pole_key(value)
        keys = case value
        when Array then value
        when String then value.gsub(/[{}"]/, "").split(",")
        else []
        end
        keys.map { |k| k.to_s.strip }.reject(&:blank?).first
      end
    end
  end
end
