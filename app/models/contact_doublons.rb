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
    cles = []
    email = contact.email.to_s.strip.downcase
    cles << [ :email, email ] if email.present?

    if contact.organisation?
      raison = raison_normalisee(contact.organisation_name)
      cles << [ :raison, raison ] if raison.present?
      tva = contact.vat_number.to_s.gsub(/[^0-9A-Za-z]/, "").upcase.delete_prefix("BE")
      cles << [ :tva, tva ] if tva.length >= 9
    else
      nom = nom_normalise(contact.first_name, contact.last_name)
      cles << [ :nom, nom ] if nom.present?
    end

    tel = Contact.chiffres_de_telephone(contact.phone.to_s)
    cles << [ :telephone, tel ] if tel.length >= 8
    cles
  end

  # « Lydie  LAMBOT », « lambot lydie », « Lydie Lambot » → la même
  # clé. Deux mots au moins.
  def self.nom_normalise(*morceaux)
    mots = mots_de(morceaux.compact.join(" "))
    mots.size >= 2 ? mots.sort.join(" ") : nil
  end

  def self.raison_normalisee(nom)
    mots = mots_de(nom) - FORMES_JURIDIQUES
    mots.empty? ? nil : mots.join(" ")
  end

  def self.mots_de(texte)
    I18n.transliterate(texte.to_s).downcase.gsub(/[^a-z0-9]+/, " ").split
  end

  private

  def calculer
    contacts = @hub.contacts.hors_demo.to_a
    return [] if contacts.size < 2

    parent = contacts.to_h { |c| [ c.id, c.id ] }
    trouver = ->(id) { parent[id] == id ? id : (parent[id] = trouver.(parent[id])) }
    raisons = Hash.new { |h, k| h[k] = Set.new }

    index = Hash.new { |h, k| h[k] = [] }
    contacts.each { |c| self.class.cles(c).each { |cle| index[[ c.kind, *cle ]] << c.id } }

    index.each do |(_, type, _), ids|
      next if ids.size < 2

      ids.each_cons(2) { |a, b| parent[trouver.(a)] = trouver.(b) }
      ids.each { |id| raisons[id] << type }
    end

    familles = contacts.group_by { |c| trouver.(c.id) }.values.select { |g| g.size > 1 }
    return [] if familles.empty?

    liens = self.class.liens_par_contact(familles.flatten.map(&:id))
    familles.map { |membres|
      Groupe.new(
        kind: membres.first.kind,
        fiches: membres.sort_by(&:id).map { |c| Fiche.new(contact: c, liens: liens[c.id]) },
        raisons: membres.flat_map { |c| raisons[c.id].to_a }.uniq.sort
      )
    }.sort_by { |g| g.a_garder.contact.display_name.to_s.downcase }
  end

  # Ce que chaque fiche porte — ce que la fusion déplacera. Une requête groupée
  # par table, pas une par fiche. Sert aussi à l'écran de fusion unitaire.
  def self.liens_par_contact(ids)
    compte = ->(rel, col = :contact_id) { rel.where(col => ids).group(col).count }
    tables = {
      inscriptions: compte.(Participant.all),
      recettes: compte.(Revenue.all),
      depenses: merge_counts(compte.(Expense.all, :supplier_contact_id), compte.(Expense.all, :beneficiary_contact_id)),
      ventes: compte.(Shop::Sale.all),
      projets: compte.(ProjectHolder.all),
      etiquettes: compte.(ContactTag.all),
      liens: merge_counts(compte.(ContactLink.all, :person_contact_id), compte.(ContactLink.all, :organisation_contact_id)),
      # C3 (v2) : ce que la fusion déplace aussi, pour que la fiche proposée
      # soit bien celle qui porte le plus.
      factures: compte.(SalesInvoice.all),
      subsides: compte.(Subsidy.all, :funder_id),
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

    textes = ids.map(&:to_s)
    LISTES_IDS.flat_map { |table, colonnes| colonnes.map { |c| [ table, c ] } }.reduce({}) do |total, (table, colonne)|
      sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, textes ])
        SELECT e.v::bigint, COUNT(*) FROM #{table}, jsonb_array_elements_text(#{table}.#{colonne}) AS e(v)
        WHERE e.v IN (?) GROUP BY e.v
      SQL
      merge_counts(total, ActiveRecord::Base.connection.select_rows(sql).to_h { |id, n| [ id.to_i, n.to_i ] })
    end
  end

  def self.merge_counts(a, b) = a.merge(b) { |_, x, y| x + y }
end
