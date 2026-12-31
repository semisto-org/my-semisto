# 2026-10-22 (Michael : « pas mal de doublons parmi les contacts ») — LES FICHES
# QUI DÉCRIVENT PROBABLEMENT LA MÊME PERSONNE, OU LA MÊME ORGANISATION.
#
# Lecture seule : cet objet ne fusionne rien. Il range les contacts d'un hub en
# GROUPES, et propose dans chaque groupe la fiche à garder ; la fusion reste un
# geste humain (`Contact#merge_into!`, écran Contacto › Doublons, API
# `POST /recordings/{id}/merge`, `bin/rails contacts:fusionner`).
#
# Deux fiches sont rapprochées quand elles partagent UNE de ces clés, toujours
# à type égal (une personne et une organisation partagent légitimement une
# adresse, cf. `Contact#email_twin_in_hub`) :
#
# • `email`     — même adresse, casse et espaces ignorés ;
# • `nom`       — même nom, accents, casse, ponctuation et ORDRE ignorés
#                 (« Lydie LAMBOT » = « Lambot Lydie ») ; deux mots au
#                 moins, sinon tous les « Marie » se ressembleraient ;
# • `telephone` — même numéro d'abonné (8 chiffres au moins, sans 0 national
#                 ni indicatif : `Contact.chiffres_de_telephone`) ;
# • `tva`       — même numéro de TVA (organisations) ;
# • `raison`    — même raison sociale sans sa forme juridique (« Natagora
#                 ASBL » = « natagora »).
#
# Les groupes sont transitifs (union-find) : A ~ B par l'e-mail et B ~ C par
# le nom font UN groupe de trois, avec les raisons de chaque rapprochement.
class ContactDoublons
  FORMES_JURIDIQUES = %w[asbl vzw aisbl ivzw sa nv srl bv sprl bvba scrl cvba sc cv scs sca snc sas sarl gmbh ltd fondation stichting].freeze

  Fiche = Struct.new(:contact, :liens, keyword_init: true) do
    def poids = liens.values.sum
  end

  Groupe = Struct.new(:kind, :fiches, :raisons, keyword_init: true) do
    # La fiche à garder : celle qui porte le plus (inscriptions, pièces,
    # étiquettes…), puis celle qui a une adresse, puis la plus ancienne.
    def a_garder
      fiches.max_by { |f| [ f.poids, f.contact.email.present? ? 1 : 0, f.contact.member_id ? 1 : 0, -f.contact.id ] }
    end

    def a_absorber = fiches - [ a_garder ]
  end

  def self.du_hub(hub) = new(hub).groupes

  def initialize(hub)
    @hub = hub
  end

  def groupes
    @groupes ||= calculer
  end

  # Les clés d'une fiche — publiques pour les tests et pour la prévention.
  def self.cles(contact)
    keys = []
    email = contact.email.to_s.strip.downcase
    keys << [ :email, email ] if email.present?

    if contact.organisation?
      reason = raison_normalisee(contact.organisation_name)
      keys << [ :raison, reason ] if reason.present?
      vat = contact.vat_number.to_s.gsub(/[^0-9A-Za-z]/, "").upcase.delete_prefix("BE")
      keys << [ :tva, vat ] if vat.length >= 9
    else
      name = nom_normalise(contact.first_name, contact.last_name)
      keys << [ :nom, name ] if name.present?
    end

    phone = Contact.chiffres_de_telephone(contact.phone.to_s)
    keys << [ :telephone, phone ] if phone.length >= 8
    keys
  end

  # « Lydie  LAMBOT », « lambot lydie », « Lydie Lambot » → la même
  # clé. Deux mots au moins.
  def self.nom_normalise(*chunks)
    words = mots_de(chunks.compact.join(" "))
    words.size >= 2 ? words.sort.join(" ") : nil
  end

  def self.raison_normalisee(name)
    words = mots_de(name) - FORMES_JURIDIQUES
    words.empty? ? nil : words.join(" ")
  end

  def self.mots_de(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, " ").split
  end

  private

  def calculer
    contacts = @hub.contacts.hors_demo.to_a
    return [] if contacts.size < 2

    parent = contacts.to_h { |c| [ c.id, c.id ] }
    find = ->(id) { parent[id] == id ? id : (parent[id] = find.(parent[id])) }
    reasons = Hash.new { |h, k| h[k] = Set.new }

    index = Hash.new { |h, k| h[k] = [] }
    contacts.each { |c| self.class.cles(c).each { |key| index[[ c.kind, *key ]] << c.id } }

    index.each do |(_, type, _), ids|
      next if ids.size < 2

      ids.each_cons(2) { |a, b| parent[find.(a)] = find.(b) }
      ids.each { |id| reasons[id] << type }
    end

    families = contacts.group_by { |c| find.(c.id) }.values.select { |g| g.size > 1 }
    return [] if families.empty?

    links = self.class.liens_par_contact(families.flatten.map(&:id))
    families.map { |members|
      Groupe.new(
        kind: members.first.kind,
        fiches: members.sort_by(&:id).map { |c| Fiche.new(contact: c, liens: links[c.id]) },
        raisons: members.flat_map { |c| reasons[c.id].to_a }.uniq.sort
      )
    }.sort_by { |g| g.a_garder.contact.display_name.to_s.downcase }
  end

  # Ce que chaque fiche porte — ce que la fusion déplacera. Une requête groupée
  # par table, pas une par fiche. Sert aussi à l'écran de fusion unitaire.
  def self.liens_par_contact(ids)
    account = ->(rel, col = :contact_id) { rel.where(col => ids).group(col).count }
    tables = {
      inscriptions: account.(Participant.all),
      recettes: account.(Revenue.all),
      depenses: merge_counts(account.(Expense.all, :supplier_contact_id), account.(Expense.all, :beneficiary_contact_id)),
      ventes: account.(Shop::Sale.all),
      projets: account.(ProjectHolder.all),
      etiquettes: account.(ContactTag.all),
      liens: merge_counts(account.(ContactLink.all, :person_contact_id), account.(ContactLink.all, :organisation_contact_id)),
      # C3 (v2) : ce que la fusion déplace aussi, pour que la fiche proposée
      # soit bien celle qui porte le plus.
      factures: account.(SalesInvoice.all),
      subsides: account.(Subsidy.all, :funder_id),
      roles: roles_academy(ids),
      commentaires: Recording.joins("INNER JOIN recordings fiches ON fiches.id = recordings.parent_id")
                             .where(fiches: { recordable_type: "Contact", recordable_id: ids })
                             .group("fiches.recordable_id").count
    }
    ids.index_with { |id| tables.transform_values { |t| t[id].to_i } }
  end

  # Les rôles Academy cités par id dans des listes jsonb : accès et animation
  # d'un projet, animation d'une séance, formateurs d'un type de formation.
  LISTES_IDS = { "projects" => %w[access_contact_ids facilitator_ids], "schedule_entries" => %w[facilitator_ids],
                 "session_program_items" => %w[facilitator_ids],
                 "training_types" => %w[trainer_ids] }.freeze

  def self.roles_academy(ids)
    return {} if ids.empty?

    texts = ids.map(&:to_s)
    LISTES_IDS.flat_map { |table, columns| columns.map { |c| [ table, c ] } }.reduce({}) do |total, (table, column)|
      sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, texts ])
        SELECT e.v::bigint, COUNT(*) FROM #{table}, jsonb_array_elements_text(#{table}.#{column}) AS e(v)
        WHERE e.v IN (?) GROUP BY e.v
      SQL
      merge_counts(total, ActiveRecord::Base.connection.select_rows(sql).to_h { |id, n| [ id.to_i, n.to_i ] })
    end
  end

  def self.merge_counts(a, b) = a.merge(b) { |_, x, y| x + y }
end
