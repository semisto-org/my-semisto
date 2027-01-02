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
# • `name`       — même nom, accents, casse, ponctuation et ORDRE ignorés
#                 (« Lydie LAMBOT » = « Lambot Lydie ») ; deux mots au
#                 moins, sinon tous les « Marie » se ressembleraient ;
# • `phone` — même numéro d'abonné (8 chiffres au moins, sans 0 national
#                 ni indicatif : `Contact.phone_figures`) ;
# • `vat`       — même numéro de TVA (organisations) ;
# • `reason`    — même raison sociale sans sa forme juridique (« Natagora
#                 ASBL » = « natagora »).
#
# Les groupes sont transitifs (union-find) : A ~ B par l'e-mail et B ~ C par
# le nom font UN groupe de trois, avec les raisons de chaque rapprochement.
class ContactDuplicates
  LEGAL_FORMS = %w[asbl vzw aisbl ivzw sa nv srl bv sprl bvba scrl cvba sc cv scs sca snc sas sarl gmbh ltd fondation stichting].freeze

  RecordView = Struct.new(:contact, :links, keyword_init: true) do
    def weight = links.values.sum
  end

  GroupItem = Struct.new(:kind, :records, :reasons, keyword_init: true) do
    # La fiche à garder : celle qui porte le plus (inscriptions, pièces,
    # étiquettes…), puis celle qui a une adresse, puis la plus ancienne.
    def to_keep
      records.max_by { |f| [ f.weight, f.contact.email.present? ? 1 : 0, f.contact.member_id ? 1 : 0, -f.contact.id ] }
    end

    def to_absorb = records - [ to_keep ]
  end

  def self.of_the_hub(hub) = new(hub).groups

  def initialize(hub)
    @hub = hub
  end

  def groups
    @groups ||= compute
  end

  # Les clés d'une fiche — publiques pour les tests et pour la prévention.
  def self.keys(contact)
    keys = []
    email = contact.email.to_s.strip.downcase
    keys << [ :email, email ] if email.present?

    if contact.organisation?
      reason = normalized_reason(contact.organisation_name)
      keys << [ :raison, reason ] if reason.present?
      vat = contact.vat_number.to_s.gsub(/[^0-9A-Za-z]/, "").upcase.delete_prefix("BE")
      keys << [ :tva, vat ] if vat.length >= 9
    else
      name = normalized_name(contact.first_name, contact.last_name)
      keys << [ :nom, name ] if name.present?
    end

    phone = Contact.phone_figures(contact.phone.to_s)
    keys << [ :telephone, phone ] if phone.length >= 8
    keys
  end

  # « Lydie  LAMBOT », « lambot lydie », « Lydie Lambot » → la même
  # clé. Deux mots au moins.
  def self.normalized_name(*chunks)
    words = words_of(chunks.compact.join(" "))
    words.size >= 2 ? words.sort.join(" ") : nil
  end

  def self.normalized_reason(name)
    words = words_of(name) - LEGAL_FORMS
    words.empty? ? nil : words.join(" ")
  end

  def self.words_of(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, " ").split
  end

  private

  def compute
    contacts = @hub.contacts.outside_demo.to_a
    return [] if contacts.size < 2

    parent = contacts.to_h { |c| [ c.id, c.id ] }
    find = ->(id) { parent[id] == id ? id : (parent[id] = find.(parent[id])) }
    reasons = Hash.new { |h, k| h[k] = Set.new }

    index = Hash.new { |h, k| h[k] = [] }
    contacts.each { |c| self.class.keys(c).each { |key| index[[ c.kind, *key ]] << c.id } }

    index.each do |(_, type, _), ids|
      next if ids.size < 2

      ids.each_cons(2) { |a, b| parent[find.(a)] = find.(b) }
      ids.each { |id| reasons[id] << type }
    end

    families = contacts.group_by { |c| find.(c.id) }.values.select { |g| g.size > 1 }
    return [] if families.empty?

    links = self.class.links_by_contact(families.flatten.map(&:id))
    families.map { |members|
      GroupItem.new(
        kind: members.first.kind,
        records: members.sort_by(&:id).map { |c| RecordView.new(contact: c, links: links[c.id]) },
        reasons: members.flat_map { |c| reasons[c.id].to_a }.uniq.sort
      )
    }.sort_by { |g| g.to_keep.contact.display_name.to_s.downcase }
  end

  # Ce que chaque fiche porte — ce que la fusion déplacera. Une requête groupée
  # par table, pas une par fiche. Sert aussi à l'écran de fusion unitaire.
  def self.links_by_contact(ids)
    account = ->(rel, col = :contact_id) { rel.where(col => ids).group(col).count }
    tables = {
      registrations: account.(Participant.all),
      revenues: account.(Revenue.all),
      expenses: merge_counts(account.(Expense.all, :supplier_contact_id), account.(Expense.all, :beneficiary_contact_id)),
      sales: account.(Shop::Sale.all),
      projects: account.(ProjectHolder.all),
      labels: account.(ContactTag.all),
      links: merge_counts(account.(ContactLink.all, :person_contact_id), account.(ContactLink.all, :organisation_contact_id)),
      # C3 (v2) : ce que la fusion déplace aussi, pour que la fiche proposée
      # soit bien celle qui porte le plus.
      invoices: account.(SalesInvoice.all),
      subsidies: account.(Subsidy.all, :funder_id),
      roles: roles_academy(ids),
      comments: Recording.joins("INNER JOIN recordings fiches ON fiches.id = recordings.parent_id")
                             .where(fiches: { recordable_type: "Contact", recordable_id: ids })
                             .group("fiches.recordable_id").count
    }
    ids.index_with { |id| tables.transform_values { |t| t[id].to_i } }
  end

  # Les rôles Academy cités par id dans des listes jsonb : accès et animation
  # d'un projet, animation d'une séance, formateurs d'un type de formation.
  LIST_IDS = { "projects" => %w[access_contact_ids facilitator_ids], "schedule_entries" => %w[facilitator_ids],
                 "session_program_items" => %w[facilitator_ids],
                 "idea_notes" => %w[facilitator_ids],
                 "training_types" => %w[trainer_ids] }.freeze

  def self.roles_academy(ids)
    return {} if ids.empty?

    texts = ids.map(&:to_s)
    LIST_IDS.flat_map { |table, columns| columns.map { |c| [ table, c ] } }.reduce({}) do |total, (table, column)|
      sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, texts ])
        SELECT e.v::bigint, COUNT(*) FROM #{table}, jsonb_array_elements_text(#{table}.#{column}) AS e(v)
        WHERE e.v IN (?) GROUP BY e.v
      SQL
      merge_counts(total, ActiveRecord::Base.connection.select_rows(sql).to_h { |id, n| [ id.to_i, n.to_i ] })
    end
  end

  def self.merge_counts(a, b) = a.merge(b) { |_, x, y| x + y }
end
