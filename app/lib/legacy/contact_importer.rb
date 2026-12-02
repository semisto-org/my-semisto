module Legacy
  # Phase 6.2a (ISC-226/227) — importe le CRM de l'ancienne app vers Contacto.
  #
  # SOURCE. Tout le CRM « organisations + personnes » de l'ancienne app vit dans
  # la table `contacts` (colonne `contact_type` = "person" | "organization"),
  # les organisations étant reliées aux personnes par la self-FK
  # `contacts.organization_id`. Le modèle racine `Organization` de l'ancienne app
  # est, lui, une entité COMPTABLE (iban / vat_subject / legal_form /
  # registration_number) sans domicile dans le `Contact` de Terranova : il relève
  # de la future couche finances, PAS de Contacto — donc hors périmètre ici
  # (divergence de schéma signalée en PR).
  #
  # CIBLE (Terranova) :
  #   • contact_type "person"        → Contact(kind: "person")   (name → first/last)
  #   • contact_type "organization"  → Contact(kind: "organisation") (name → organisation_name)
  #   • contacts.organization_id     → ContactLink(person ↔ organisation)  [même hub]
  #   • contact_tags (name par ligne)→ Tag(hub, name) partagé + ContactTag (jointure)
  #
  # FORME DES LIGNES (pré-jointes, comme UserImporter). Chaque `row` est un Hash :
  #   { id:, name:, email:, phone:, region:, linkedin_url:, notes:,
  #     contact_type:, organization_id:, tags: ["bénévole", …] }
  # `tags` = les `contact_tags.name` de la ligne (l'appelant joint la table
  # `contact_tags`). `organization_id` = la self-FK legacy vers la ligne org.
  #
  # HUB. L'ancienne app est mono-lab (LegacyDisposition : lab → Hub, 1→1) : un run
  # cible donc un unique hub, passé au constructeur.
  #
  #   Legacy::ContactImporter.new(hub: hub).run(rows)
  #
  # INVARIANTS hérités de Legacy::Importer (idempotence par LegacyRef ; fusion par
  # email qui n'écrit QUE les champs vides ; écriture via le modèle ; refs non
  # résolues jamais perdues). Les organisations doivent être importées AVANT les
  # personnes qui les référencent pour que le lien se résolve dès le premier run ;
  # sinon le lien est loggé non-résolu et se répare au rejeu (le rejeu est sûr) —
  # c'est le propre de l'étrangleur.
  class ContactImporter < Importer
    # Compteurs additifs propres au CRM (au-delà du Report contact-level de base) :
    # ContactLink et ContactTag sont des jointures, pas des champs de Contact.
    attr_reader :hub, :links_created, :tags_added

    def initialize(hub:)
      @hub = hub
      @links_created = 0
      @tags_added = 0
      super()
    end

    def legacy_table = "contacts"
    def target_class = Contact

    private

    def attributes(row)
      base = {
        hub: hub,
        email: row[:email].presence,
        phone: row[:phone].presence,
        region: row[:region].presence,
        # Durcissement (UrlWeb) : un LinkedIn en texte libre est laissé de côté,
        # la ligne s'importe quand même.
        linkedin_url: UrlWeb.importable(row[:linkedin_url]),
        notes: rich_body(row[:notes].presence)
      }

      if organisation?(row)
        base[:kind] = "organisation"
        base[:organisation_name] = row[:name].presence
      else
        base[:kind] = "person"
        base[:first_name], base[:last_name] = split_name(row[:name])
      end

      base.compact
    end

    # Fusion par email (ISA 2026-07-02 c), scopée au hub cible ET au même kind :
    # deux enregistrements de kind différents ne fusionnent jamais (ContactLink
    # dépend de la distinction). Email vide → nil → création (Contact tolère un
    # email vide, contrairement à User).
    def match_existing(row)
      return nil if row[:email].blank?
      kind = organisation?(row) ? "organisation" : "person"
      merge_by_email(hub.contacts.where(kind: kind), row[:email], column: :email)
    end

    # Hook post-save : après création/fusion/rejeu du Contact, on matérialise les
    # jointures — additives et idempotentes, jamais destructrices (on n'enlève
    # jamais un tag/lien présent en prod vivante).
    def after_import_row(contact, row, _ref)
      ensure_tags(contact, row)
      ensure_organisation_link(contact, row)
    end

    # Tags : `contact_tags.name` (chaîne par ligne dans l'ancienne app) → `Tag`
    # PARTAGÉ par hub (name unique, insensible à la casse) + jointure `ContactTag`.
    def ensure_tags(contact, row)
      Array(row[:tags]).each do |raw|
        name = raw.to_s.strip
        next if name.blank?

        tag = hub.tags.where("LOWER(name) = ?", name.downcase).first || hub.tags.create!(name: name)
        next if ContactTag.exists?(contact_id: contact.id, tag_id: tag.id)

        contact.tags << tag
        @tags_added += 1
      end
    end

    # Lien personne → organisation : résout la self-FK legacy `organization_id`
    # vers la NOUVELLE org via son LegacyRef (chaînage étrangleur). Org pas encore
    # importée → loggée non-résolue (réparée au rejeu). Idempotent (paire unique).
    def ensure_organisation_link(contact, row)
      return unless contact.person?
      return if row[:organization_id].blank?

      organisation = resolve!(row, fk_column: "organization_id", legacy_table: "contacts", legacy_id: row[:organization_id])
      return unless organisation
      return if ContactLink.exists?(person_contact_id: contact.id, organisation_contact_id: organisation.id)

      ContactLink.create!(person: contact, organisation: organisation)
      @links_created += 1
    end

    def organisation?(row) = row[:contact_type].to_s == "organization"

    # `contacts.name` legacy (chaîne unique) → first_name / last_name. Premier
    # token = prénom, le reste = nom. Un seul token → prénom seul. Vide → [nil, nil]
    # (Contact n'exige pas de nom).
    def split_name(name)
      parts = name.to_s.strip.split(/\s+/)
      case parts.size
      when 0 then [ nil, nil ]
      when 1 then [ parts.first, nil ]
      else [ parts.first, parts[1..].join(" ") ]
      end
    end
  end
end
