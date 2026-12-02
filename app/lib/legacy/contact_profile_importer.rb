module Legacy
  # Phase 9.4 (ISC-229) — profil PORTAIL d'un contact legacy → `Member`.
  #
  # SOURCE : la table legacy `contacts` (mêmes lignes que ContactImporter, qui
  # alimente le CRM `Contact` hub-scopé). Ce volet en projette la FACETTE PORTAIL
  # (annuaire My Semisto) sur l'identité GLOBALE `Member` — jamais le CRM. On ne
  # traite que les contacts qui ONT un profil portail : `visible_in_directory`, ou
  # au moins un champ bio/ville/tél/compétences/géo/LinkedIn rempli (l'avatar seul
  # n'est pas détectable depuis la ligne — voir TODO avatar plus bas).
  #
  # CIBLE : `Member` résolu PAR EMAIL (find-or-create ; l'email est la clé naturelle
  # unique du Member, normalisée en minuscules). Un Member peut préexister (backfill
  # depuis les Users, ou MemberImporter) — on ne le duplique jamais.
  #
  # NAMESPACE LegacyRef DÉDIÉ (`contact_profiles`) — surtout PAS `contacts`, réservé
  # par ContactImporter (`contacts`→`Contact`, résolu par les inscriptions Academy).
  # Réutiliser `contacts` re-pointerait ce mapping vers un Member et casserait la
  # résolution des contacts d'inscription. `contact_profiles`→`Member` est disjoint.
  #
  # STRATÉGIE D'ÉCRITURE (spécifique, ISC-229) — « legacy ne remplit que les trous,
  # SAUF au premier import » :
  #   • premier import (aucun LegacyRef) = COPIE FRANCHE : les valeurs legacy
  #     PRÉSENTES écrasent le Member (l'import fait autorité au tout premier passage,
  #     ex. un Member auto-créé au backfill n'a qu'email/nom) ;
  #   • rejeu (LegacyRef présent) = REMPLIT LES TROUS seulement : on n'écrase jamais
  #     un champ déjà rempli côté 2026 (le membre a pu éditer son profil).
  # Dans les DEUX cas, une valeur legacy VIDE n'écrase JAMAIS une valeur 2026
  # présente (on ne vide pas un profil).
  #
  # AVATAR (ActiveStorage `contacts.avatar_image`) : NON traité ici, mais CÂBLÉ (M.1b).
  # Le ré-attachement des binaires est un volet TRANSVERSAL (Legacy::AttachmentImporter,
  # lecture de `active_storage_*` + archive disque) : la règle DIRECT_TARGETS
  # `["Contact","avatar_image"] → contact_profiles / member.avatar_image` résout le
  # Member via le LegacyRef `contact_profiles` posé ici et attache l'avatar dessus.
  # Les scalaires du profil sont importés indépendamment du binaire.
  class ContactProfileImporter < Importer
    # Colonnes de profil portées de `contacts` legacy → `Member`. `region`/`address`
    # legacy n'ont PAS de colonne sur Member (ISC-278) : intentionnellement écartées
    # (on ne mappe que les colonnes réellement présentes sur la cible).
    SCALAR_COLUMNS = %i[bio city phone expertise latitude longitude linkedin_url].freeze

    def legacy_table = "contact_profiles"
    def target_class = Member

    private

    # import_row entièrement redéfini : la cible est résolue par EMAIL (pas la
    # find-by-natural-key générique de la base) et la sémantique d'écriture diffère
    # (copie franche au 1er import vs remplissage de trous au rejeu). On réutilise
    # néanmoins le `run` de la base (itération + rescue par ligne + Report).
    def import_row(row)
      unless importable?(row)
        report.skipped += 1
        return
      end

      if (ref = LegacyRef.for(legacy_table, row.fetch(:id)))
        apply_profile(ref.new_record, row, frank: false) # rejeu → remplit les trous
        return
      end

      member = resolve_or_create_member(row) # 1er import → copie franche
      LegacyRef.link!(legacy_table, row.fetch(:id), member)
    end

    # Un contact legacy avec un profil portail ET un email (le Member l'exige).
    def importable?(row)
      row[:email].present? && portal_profile?(row)
    end

    def portal_profile?(row)
      bool(row[:visible_in_directory]) || SCALAR_COLUMNS.any? { |c| row[c].present? }
    end

    # Member par email (normalisé). Existant → copie franche des champs présents ;
    # absent → création avec nom/locale + profil.
    def resolve_or_create_member(row)
      email = row[:email].to_s.strip.downcase
      if (member = Member.find_by(email: email))
        apply_profile(member, row, frank: true)
        member
      else
        member = Member.new(email: email, name: row[:name].presence)
        member.assign_attributes(profile_changes(row, member: nil, frank: true))
        member.save!
        report.created += 1
        member
      end
    end

    # Applique le profil selon la stratégie (frank = copie franche, sinon trous).
    def apply_profile(member, row, frank:)
      changes = profile_changes(row, member: member, frank: frank)
      if changes.empty?
        report.unchanged += 1
      else
        member.update!(changes)
        report.enriched += 1
      end
    end

    # Diff à appliquer. Une valeur legacy vide n'est jamais posée (pas d'écrasement
    # par du vide). En mode trous, on ne pose que si le champ 2026 est vide.
    def profile_changes(row, member:, frank:)
      changes = {}
      allowed_columns.each do |col|
        val = row[col]
        # Durcissement (UrlWeb) : un LinkedIn en texte libre est laissé de côté.
        val = UrlWeb.importable(val) if col == :linkedin_url
        next if val.blank?
        current = member&.public_send(col)
        changes[col] = val if frank || current.blank?
      end
      # visible_in_directory (booléen) : valeur définie, pas un « trou » — posée
      # uniquement en copie franche (le 1er import fait autorité), jamais au rejeu.
      changes[:visible_in_directory] = bool(row[:visible_in_directory]) if frank && !row[:visible_in_directory].nil?
      changes
    end

    def allowed_columns
      @allowed_columns ||= SCALAR_COLUMNS & Member.column_names.map(&:to_sym)
    end

    def bool(value) = ActiveModel::Type::Boolean.new.cast(value)
  end
end
