# v2 : la recherche, tous mes hubs fusionnés (comme « Mes tâches », l'Agenda et
# les Projets).
#
# Aucune règle d'accès n'est réécrite ici. Hub par hub, on reprend celle de
# l'écran v1 (`SearchController#build_results`) :
#   · `Recording.visible_to(user, hub)` : le projet est dans le hub ET (ouvert à
#     tous, OU j'en suis membre, OU je suis admin du hub). Ni `openable_by` ni
#     la vitrine Academy : une session dont je ne suis pas ne remonte pas dans
#     une recherche (ISC-1073/1074) ;
#   · `Recording.search` : titre ou corps riche, insensible aux accents, jamais
#     `builder_notes` (ISC-1152) ;
#   · `active` : ni corbeille ni archivé.
# Les facettes de la v1 suivent : outil (chats compris), tri, période, personne, projets
# (dont le projet courant, `scope=current`), « masquer les chats et les messages directs »,
# « inclure les archivés ». S'y ajoutent les trois autres sections de la page v1 :
# les projets (nom), les conversations (lignes de chat et messages directs) et les
# contacts du hub, chacune avec la règle d'accès de la v1.
#
# Contrairement à la v1 (le hub de la session), l'écran réunit tous mes hubs ; `hub_id`
# le ramène à UN de mes hubs (jamais un hub dont je ne suis pas membre).
class RecherchePersonnelle
  OUTILS = SearchController::TOOL_FACETS
  TRIS = SearchController::SORTS
  PERIODES = SearchController::TIME_RANGES
  LIMITE = 100 # comme la v1, mais pour tous les hubs réunis
  EXTRAIT = 160
  Q_MAX = 200 # au-delà, ce n'est plus une recherche
  PROJETS_MAX = 20 # puces de projets retenues
  CONTACTS_LIMITE = 20 # comme la v1, par hub
  CONVERSATIONS_LIMITE = SearchController::CONVERSATION_LIMIT # 50, comme la v1

  attr_reader :user, :q, :outil, :tri, :periode, :sans_chats, :archives

  # `personne` : un id d'auteur ; `projets` : des ids de projets ; `portee`/`projet` : le
  # `scope=current&project_id=` de la v1 (Maj+Entrée), qui REMPLACE `projets` ; `hub_id` : un
  # seul de mes hubs. Tout ce qui est inconnu ou hors de mes hubs tombe sans bruit.
  def initialize(user, q:, outil: nil, tri: nil, periode: nil, personne: nil, sans_chats: false,
                 archives: false, projets: nil, portee: nil, projet: nil, hub_id: nil, contacts: true)
    @user = user
    @contacts_permis = contacts
    @q = q.to_s.strip.first(Q_MAX)
    @outil = OUTILS.key?(outil.to_s) ? outil.to_s : nil
    @tri = TRIS.include?(tri.to_s) ? tri.to_s : "best_match"
    @periode = PERIODES.include?(periode.to_s) ? periode.to_s : "last_12_months"
    @sans_chats = ActiveModel::Type::Boolean.new.cast(sans_chats) == true
    @archives = ActiveModel::Type::Boolean.new.cast(archives) == true
    @personne_demandee = entier(personne)
    @hub_demande = entier(hub_id)
    ids = portee.to_s == "current" && entier(projet) ? [ entier(projet) ] : Array(projets).flat_map { _1.to_s.split(",") }.filter_map { entier(_1) }
    @projets_demandes = ids.uniq.first(PROJETS_MAX)
  end

  # Tous mes hubs (le sélecteur), dans l'ordre d'arrivée.
  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  # Les hubs où l'on cherche : celui qu'on a demandé s'il est des miens, sinon tous.
  def hubs_cherches
    @hubs_cherches ||= hubs.select { _1.id == @hub_demande }.presence || hubs
  end

  # Le hub retenu quand on cherche dans UN seul (celui qu'on a demandé, s'il est des miens).
  def hub_id = hubs.any? { _1.id == @hub_demande } ? @hub_demande : nil

  # Les personnes que je peux choisir : celles de mes hubs cherchés (la v1 : celles du hub).
  def personnes
    @personnes ||= User.joins(:memberships).where(memberships: { hub_id: hubs_cherches.map(&:id) }).distinct.par_nom
                       .map { { id: _1.id, name: _1.display_name } }
  end

  # Un auteur hors de mes hubs cherchés est ignoré (et l'écran le dit) : la v1 le laissait
  # filtrer sur un id quelconque, sans résultat.
  def personne_id
    return nil unless @personne_demandee

    @personne_id ||= personnes.any? { _1[:id] == @personne_demandee } ? @personne_demandee : nil
  end

  def personne_ignoree? = @personne_demandee.present? && personne_id.nil?

  # Les projets que la recherche peut restreindre, tels que la v1 les accepte : tout projet
  # lisible (`accessible_to`, archivé compris : on arrive de la page d'un projet archivé),
  # jamais celui d'un autre hub ou fermé.
  def projets_retenus
    @projets_retenus ||= if @projets_demandes.empty?
      []
    else
      hubs_cherches.flat_map { |hub| Project.accessible_to(user, hub).where(id: @projets_demandes).to_a }
                   .sort_by { [ _1.name.to_s.downcase, _1.id ] }
    end
  end

  def projet_ids = projets_retenus.map(&:id)

  def as_json(*)
    {
      q: q, outil: outil, tri: tri, periode: periode,
      personne: personne_id, personne_ignoree: personne_ignoree?,
      sans_chats: sans_chats, archives: archives, hub_id: hub_id,
      projets: projets_retenus.map { { id: _1.id, name: _1.name } },
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      outils: OUTILS.keys.map { |k| { key: k, label: I18n.t("ui.search_facet_#{k}") } },
      resultats: resultats,
      tronque: tronque?,
      projets_trouves: projets_trouves,
      conversations: conversations,
      contacts: contacts,
      facettes: facettes
    }
  end

  def resultats
    return [] if q.blank?

    @resultats ||= begin
      # Un même recording peut sortir de plusieurs hubs : l'exception Builder de
      # `visible_to` ouvre le projet builder depuis CHACUN de mes hubs. On le
      # garde une fois, sous le hub de son projet s'il est à moi, sinon sous le
      # premier des miens qui le montre (comme la porte /ouvrir).
      vus = {}
      hubs_cherches.each do |hub|
        du_hub(hub).each do |r|
          vus[r.id] = [ r, hub ] if !vus.key?(r.id) || r.bucket.hub_id == hub.id
        end
      end
      lignes = tries(vus.values)
      @tronque = lignes.size > LIMITE
      lignes = lignes.first(LIMITE)
      precharger(lignes.map(&:first))
      lignes.map { |r, hub| ligne(r, hub) }
    end
  end

  # Les projets dont le NOM contient le terme (la section « Projets » de la v1) : la règle
  # de la liste des projets (`consultables_en_recherche`), hub par hub. Les filtres de
  # la page ne les touchent pas, comme en v1.
  def projets_trouves
    return [] if q.blank?

    motif = /#{Regexp.escape(q)}/i
    @projets_trouves ||= hubs_cherches.flat_map do |hub|
      projets_du(hub).select { _1.name.to_s.match?(motif) }.map { { id: _1.id, name: _1.name, hub_id: hub.id } }
    end
  end

  # Les lignes de chat et les messages directs (#801), hors spine : leur propre section. Les
  # deux sont bornés par ma visibilité (mes salons, mes conversations) avant tout ILIKE.
  def conversations
    return [] if q.blank? || sans_chats
    # La facette d'outil est une restriction : sous « Messages » ou « Tâches » elles n'ont
    # rien à faire ; sous « Chats » elles sont le sujet.
    return [] if outil.present? && outil != "chats"

    @conversations ||= hubs_cherches.flat_map { |hub| lignes_de_chat(hub) + (projet_ids.any? ? [] : messages_directs(hub)) }
                                    .sort_by { -_1[:at].to_i }.first(CONVERSATIONS_LIMITE)
                                    .map { |h| h.except(:at) }
  end

  # La section « Contacts » : ceux du hub dont le nom, l'organisation ou l'e-mail contient le
  # terme, comme la v1 (20 au plus par hub, nom et e-mail, sans lien).
  def contacts
    return [] if q.blank? || !@contacts_permis

    @contacts ||= begin
      like = "%#{Contact.sanitize_sql_like(q)}%"
      hubs_cherches.flat_map do |hub|
        Contact.where(hub: hub)
               .where("first_name ILIKE :l OR last_name ILIKE :l OR organisation_name ILIKE :l OR email ILIKE :l", l: like)
               .limit(CONTACTS_LIMITE)
               .map { { id: _1.id, nom: _1.display_name, email: _1.email, hub_id: hub.id } }
      end
    end
  end

  # Les listes des filtres : personnes de mes hubs cherchés, projets que je peux restreindre.
  # Rien de plus que ce que la v1 propose dans ses menus.
  def facettes
    return { personnes: [], projets: [] } if q.blank?

    { personnes: personnes,
      projets: hubs_cherches.flat_map { |hub| projets_du(hub).map { { id: _1.id, name: _1.name, hub_id: hub.id } } } }
  end

  # Plus de LIMITE résultats : l'écran le dit (« précise ta recherche »).
  def tronque?
    resultats
    @tronque || false
  end

  private

  def entier(valeur)
    v = valeur.to_s
    v.match?(/\A\d{1,12}\z/) && v.to_i.positive? ? v.to_i : nil
  end

  def projets_du(hub)
    (@projets_du ||= {})[hub.id] ||= Project.consultables_en_recherche(user, hub).to_a
  end

  def lignes_de_chat(hub)
    lignes = CampfireLine.visible_to(user, hub).search(q)
    # Auteur, période et projets sont poussés DANS la requête : filtrer après le plafond
    # perdrait des résultats en silence.
    lignes = lignes.where(creator_id: personne_id) if personne_id
    lignes = lignes.where("campfire_lines.created_at >= ?", 12.months.ago) if periode == "last_12_months"
    if projet_ids.any?
      salons = Campfire.joins(:recording)
                       .where(recordings: { bucket_type: "Project", bucket_id: projet_ids })
                       .select(:id)
      lignes = lignes.where(campfire_id: salons)
    end

    lignes.includes(:creator, campfire: { recording: :bucket })
          .order(created_at: :desc).limit(CONVERSATIONS_LIMITE)
          .filter_map do |ligne|
      salon = ligne.campfire.recording
      next unless salon # un salon sans recording n'a pas d'écran où mener

      conversation(:chat, ligne.body, ligne.creator, ligne.created_at, hub,
                   lieu: "#{salon.title} · #{salon.bucket.name}",
                   url: Messagerie::Liens.salon(salon, message: ligne.id, hub: hub.id))
    end
  end

  def messages_directs(hub)
    messages = PingMessage.visible_to(user, hub).search(q)
    messages = messages.where(creator_id: personne_id) if personne_id
    messages = messages.where("ping_messages.created_at >= ?", 12.months.ago) if periode == "last_12_months"

    messages.includes(:creator, ping_conversation: :participants)
            .order(created_at: :desc).limit(CONVERSATIONS_LIMITE)
            .map do |message|
      autres = message.ping_conversation.participants.reject { _1.id == user.id }
      conversation(:ping, message.body, message.creator, message.created_at, hub,
                   lieu: autres.map(&:display_name).join(", ").presence || I18n.t("ui.search_ping_seul"),
                   url: Messagerie::Liens.direct(message.ping_conversation, message: message.id, hub: hub.id))
    end
  end

  def conversation(genre, texte, auteur, date, hub, lieu:, url:)
    { kind: genre.to_s, label: I18n.t("ui.search_kind_#{genre}"), extrait: segments(texte.to_s), auteur: auteur&.display_name,
      date: date.iso8601, at: date, lieu: lieu, url: url, hub_id: hub.id }
  end

  # Un texte nu, en segments : l'écran surligne les `trouve` sans jamais injecter de HTML.
  def segments(texte)
    fenetre = helpers.search_plain_excerpt(texte, q, length: EXTRAIT)
    fenetre.split(/(#{Regexp.escape(q)})/i).reject(&:empty?).map { |morceau| { texte: morceau, trouve: morceau.casecmp?(q) } }
  end

  # La requête de l'écran v1 (`SearchController#build_results`), ordre compris,
  # AVANT la limite. Une ligne de plus que la limite dit qu'on a tronqué.
  def du_hub(hub)
    scope = Recording.visible_to(user, hub).search(q)
                     .preload(:creator, :recordable, bucket: :hub, parent: [ :parent, :recordable ])
    scope = archives ? scope.where(status: %w[active archived]) : scope.active
    scope = scope.where(bucket_id: projet_ids) if projet_ids.any?
    scope = scope.where(recordable_type: OUTILS[outil]) if outil
    scope = scope.where(creator_id: personne_id) if personne_id
    scope = scope.without_chats if sans_chats
    scope = scope.where("recordings.updated_at >= ?", 12.months.ago) if periode == "last_12_months"
    scope.search_order(q, tri).limit(LIMITE + 1).to_a
  end

  # La fusion des hubs garde l'ordre de la v1 : le rang `match_rank` (titre
  # avant corps) calculé par la base, puis la fraîcheur.
  def tries(lignes)
    lignes.sort_by do |r, _|
      rang = tri == "best_match" ? r.match_rank.to_i : 0
      [ rang, -r.updated_at.to_f, -r.id ]
    end
  end

  # En requêtes groupées, jamais une par ligne : le corps riche (l'extrait) et
  # les assignés des tâches (ISC-176).
  def precharger(recordings)
    avec_corps = recordings.map(&:recordable).select { _1.class.reflect_on_association(:rich_text_body) }
    ActiveRecord::Associations::Preloader.new(records: avec_corps, associations: :rich_text_body).call if avec_corps.any?
    taches = recordings.select { _1.recordable_type == "Todo" }.map(&:recordable)
    ActiveRecord::Associations::Preloader.new(records: taches, associations: :assignees).call if taches.any?
  end

  def ligne(recording, hub)
    {
      id: recording.id,
      hub_id: hub.id,
      type: recording.recordable_type,
      type_label: helpers.recordable_label(recording.recordable_type),
      title: recording.title.to_s,
      annule: recording.recordable_type == "ScheduleEntry" && recording.recordable.cancelled?,
      contenant: helpers.search_holder_label(recording),
      extrait: extrait(recording),
      projet: { id: recording.bucket.id, name: recording.bucket.name },
      auteur: recording.creator&.display_name,
      date: recording.updated_at.iso8601,
      evenement: evenement(recording),
      tache: tache(recording)
    }
  end

  # L'heure d'un événement, comme la v1 : début, ou journée entière.
  def evenement(recording)
    return nil unless recording.recordable_type == "ScheduleEntry"

    e = recording.recordable
    { debut: e.starts_at&.iso8601, toute_la_journee: e.all_day? }
  end

  # L'état d'une tâche, comme la v1 : faite ou non, et ses assignés.
  def tache(recording)
    return nil unless recording.recordable_type == "Todo"

    t = recording.recordable
    { faite: t.completed?, assignes: t.assignees.map(&:display_name) }
  end

  # L'extrait de la v1 (`search_excerpt`), en segments : l'app web surligne les
  # segments `trouve` sans jamais injecter de HTML. Nil quand il n'y a pas de
  # corps : la v1 retombait alors sur le titre, déjà affiché juste au-dessus.
  def extrait(recording)
    body = recording.recordable.respond_to?(:body) ? recording.recordable.body : nil
    texte = body&.to_plain_text.to_s.squish
    return nil if texte.blank?

    segments(texte)
  end

  def helpers = ApplicationController.helpers
end
