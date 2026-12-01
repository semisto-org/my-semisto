module Legacy
  # ISC-226/227 — classe de base des importeurs de l'ancienne app, en étrangleur.
  # Invariants garantis pour toute sous-classe :
  #   • idempotence — rejouer un import = zéro doublon (find-by-LegacyRef d'abord) ;
  #   • fusion par email — match → enrichit les champs VIDES de l'existant (jamais
  #     d'écrasement en prod vivante), pas de match → création (ISA 2026-07-02 c) ;
  #   • rapport de run — créés / enrichis / inchangés / non résolus par table ;
  #   • refs non résolues — jamais perdues (LegacyUnresolvedRef, ISC-227) ;
  #   • écriture VIA LE MODÈLE (`.save!` / `.update!`) — jamais `insert_all`/SQL
  #     brut : les validations, callbacks et invariants Spine s'appliquent (sinon
  #     un import recréerait le trou des guards contournés).
  #
  # Une sous-classe déclare `legacy_table`, `target_class`, `attributes(row)`, et
  # (optionnel) `match_existing(row)` pour la fusion + `create_only_attributes(row)`.
  # Voir Legacy::UserImporter pour le patron de référence des Phases 6-9.
  class Importer
    # Champs devenus ActionText (Trix, 2026-07-07) : le HTML legacy (TipTap) passe
    # tel quel ; le texte brut est échappé et garde ses retours à la ligne. Sans
    # ça, un import assignerait du texte nu dont les \n disparaissent au rendu.
    def self.rich_body(value)
      return nil if value.blank?
      return value if value.include?("<")
      "<div>#{ERB::Util.html_escape(value).gsub(/\r?\n/, "<br>")}</div>"
    end

    def rich_body(value) = self.class.rich_body(value)

    Report = Struct.new(:table, :created, :enriched, :unchanged, :unresolved, :skipped, :errors, keyword_init: true) do
      def to_h = { table: table, created: created, enriched: enriched, unchanged: unchanged, unresolved: unresolved, skipped: skipped, errors: errors }
      def imported = created + enriched + unchanged
    end

    attr_reader :report

    def initialize
      @report = Report.new(table: legacy_table, created: 0, enriched: 0, unchanged: 0, unresolved: 0, skipped: 0, errors: [])
    end

    # Nom de la table legacy (ex. "users"). — sous-classe
    def legacy_table = raise NotImplementedError, "#{self.class} doit déclarer legacy_table"

    # Classe cible du nouvel univers (ex. User). — sous-classe
    def target_class = raise NotImplementedError, "#{self.class} doit déclarer target_class"

    # Importe une collection de lignes (chacune un Hash de colonnes legacy, clé
    # `:id` = clé primaire legacy). Idempotent. Retourne le Report du run.
    #
    # Granularité : **par enregistrement** (pas de transaction englobante) — une
    # ligne corrompue ne doit pas annuler les milliers de lignes déjà importées.
    # Chaque `save!` est sa propre transaction. Une ligne invalide est SKIPPÉE et
    # JOURNALISÉE (`report.skipped` / `report.errors`) — jamais silencieuse, jamais
    # bloquante (plan §3bis M6/m4 : « zéro drop non attendu » se vérifie au rapport
    # de réconciliation, pas en interrompant un run de 6 ans d'historique). Le rejeu
    # après correction est sûr (idempotence LegacyRef).
    def run(rows)
      Array(rows).each do |row|
        row = row.symbolize_keys
        begin
          import_row(row)
        rescue ActiveRecord::ActiveRecordError, KeyError, ArgumentError, TypeError => e
          report.skipped += 1
          report.errors << { id: row[:id], error: "#{e.class}: #{e.message.to_s.truncate(200)}" }
          Rails.logger.warn("[Legacy::Importer] SKIP #{legacy_table}##{row[:id]} — #{e.class}: #{e.message}")
        end
      end
      Rails.logger.info("[Legacy::Importer] #{report.to_h}")
      report
    end

    private

    # Attributs du nouveau modèle dérivés d'une ligne legacy. — sous-classe
    def attributes(row) = raise NotImplementedError, "#{self.class} doit déclarer attributes(row)"

    # Attributs posés UNIQUEMENT à la création (ex. mot de passe). — sous-classe (défaut {})
    def create_only_attributes(_row) = {}

    # HOOK DE CRÉATION (point d'extension). Construit la cible à la création, à
    # partir des attributs déjà fusionnés (`attributes` + `create_only_attributes`).
    # Défaut : instancie le modèle cible — la base la persiste ensuite via `.save!`.
    # Les sous-classes dont la cible est un recordable l'overrident pour composer
    # via la SPINE (`Recording.compose!`), retournant un enregistrement DÉJÀ
    # persisté (la base ne le re-sauve pas). Peut retourner `nil` quand une FK
    # requise n'est pas encore résolue (déjà loggée via `resolve!`) : la création
    # est alors différée — ni cible ni LegacyRef écrits — et reconstruite au rejeu
    # (le propre de l'étrangleur). — sous-classe (défaut : target_class.new)
    def build_record(attrs, _row) = target_class.new(attrs)

    # HOOK POST-PERSISTANCE (point d'extension). Appelé après CHAQUE ligne dont la
    # cible est en base — création, fusion par email, ET rejeu (enrich/inchangé) —
    # mais JAMAIS quand la création est différée (build_record → nil). Sert à
    # matérialiser les associations (tags, liens org, enrôlements, grants, séances,
    # présences…) : logique additive et idempotente, jamais destructrice (la prod
    # vivante fait foi). `record` = la cible persistée ; `ref` = son LegacyRef.
    # Défaut : no-op. — sous-classe
    def after_import_row(_record, _row, _ref) = nil

    # Enregistrement existant à fusionner (fusion par email/natural key), ou nil
    # pour créer. — sous-classe (défaut : aucune fusion)
    def match_existing(_row) = nil

    # Helper de fusion par email (ISA 2026-07-02 c) : match dans `scope`, ou nil.
    # `scope` doit résoudre à ≤1 enregistrement (contrainte d'unicité du modèle
    # cible — ex. index unique users.email_address) ; email vide → nil (création).
    def merge_by_email(scope, email, column: :email_address)
      return nil if email.blank?
      scope.find_by(column => email)
    end

    # Cœur du pattern étrangleur : résout une FK legacy vers le NOUVEL
    # enregistrement d'un domaine DÉJÀ importé, via son LegacyRef. Les importeurs
    # de domaine chaînent ainsi (import A puis import B qui pointe A) sans jamais
    # manipuler les clés legacy. Domaine cible pas encore importé → loggé
    # non-résolu (ISC-227, réconcilié en Phase 10) et retourne nil.
    def resolve!(row, fk_column:, legacy_table:, legacy_id:)
      return nil if legacy_id.blank?
      if (ref = LegacyRef.for(legacy_table, legacy_id))
        ref.new_record
      else
        unresolved!(row, fk_column: fk_column, target_table: legacy_table, target_legacy_id: legacy_id)
        nil
      end
    end

    # ISC-227 — enregistre une FK vers un domaine pas encore importé (réconciliée
    # en Phase 10) ; idempotent, jamais perdue.
    def unresolved!(row, fk_column:, target_table:, target_legacy_id:)
      LegacyUnresolvedRef.log!(
        from_table: legacy_table, from_legacy_id: row.fetch(:id),
        fk_column: fk_column, target_table: target_table, target_legacy_id: target_legacy_id
      )
      report.unresolved += 1
    end

    def import_row(row)
      legacy_id = row.fetch(:id)

      if (ref = LegacyRef.for(legacy_table, legacy_id))
        record = ref.new_record
        enrich(record, attributes(row))          # déjà importé → rejeu idempotent
      elsif (existing = match_existing(row))
        enrich(existing, attributes(row))         # fusion par email
        ref = LegacyRef.link!(legacy_table, legacy_id, existing)
        record = existing
      else
        record = build_record(attributes(row).merge(create_only_attributes(row)).merge(timestamp_attributes(row)), row)
        return if record.nil?                     # FK requise non résolue (déjà loggée) → différé
        record.save! unless record.persisted?     # défaut : new → save ; spine : déjà persisté
        ref = LegacyRef.link!(legacy_table, legacy_id, record)
        report.created += 1
        restamp = timestamp_attributes(row)
      end

      after_import_row(record, row, ref)
      # Fidélité M2 : les champs ActionText (RichText, `touch: true`) écrasent
      # updated_at pendant leur sauvegarde — on repose les timestamps legacy en
      # dernier, hors callbacks. Création uniquement (enrich = prod vivante fait foi).
      record.update_columns(restamp) if restamp.present?
    end

    # Fidélité temporelle (plan §3bis M2, principe ISA) : à la CRÉATION, les
    # timestamps legacy sont posés explicitement — Rails n'écrase created_at/
    # updated_at que s'ils sont nil à l'insertion. Jamais appliqué aux chemins
    # enrich/rejeu (la prod vivante fait foi, on ne réécrit pas l'historique d'un
    # enregistrement existant). Ne mappe que les colonnes que la cible possède.
    def timestamp_attributes(row)
      %i[created_at updated_at]
        .filter_map { |c| [ c, row[c] ] if row[c].present? && target_class.column_names.include?(c.to_s) }
        .to_h
    end

    # N'écrit QUE les champs vides de l'existant — la prod vivante fait foi.
    def enrich(record, attrs)
      fillable = attrs.select { |name, _| record.respond_to?(name) && record.public_send(name).blank? }
      if fillable.empty?
        report.unchanged += 1
      else
        record.update!(fillable)
        report.enriched += 1
      end
    end
  end
end
