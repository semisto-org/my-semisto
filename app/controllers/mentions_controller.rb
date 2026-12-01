class MentionsController < ApplicationController
  before_action :require_hub

  SUGGESTION_LIMIT = 8

  # #109 (Basecamp art. 1086) — la source du typeahead @mention.
  #
  # HTML (ISC-610) : le contrat `<lexxy-prompt-item>` du système de prompts NATIF
  # de Lexxy — chargé UNE fois par éditeur (source différée), puis filtré côté
  # client sur l'attribut `search`. D'où un index SANS limite ni filtre serveur.
  # Trois pièces, jamais mélangées :
  #   - défaut : le HUB courant — personnes + groupes entrelacés alphabétiquement
  #     (art. 1086), insertion du `@handle` exact que `MentionParser` résout au
  #     publish ;
  #   - `?campfire_id=` : les membres du PROJET du salon (la pièce fermée
  #     d'ISC-483), insertion du `@Nom` que `MentionScan` résout ;
  #   - `?ping_id=` : les participants de la conversation (ISC-65/75) — un ping
  #     est invisible à qui n'y participe pas, sa source de mentions aussi.
  #
  # JSON : l'ancien contrat #109 (menu Trix, mort avec « Lexxy partout ») —
  # conservé tel quel : ses tests de frontière (isolation stricte inter-hubs)
  # documentent la règle, et le contrat reste utile à un client API.
  def index
    respond_to do |format|
      format.html { render_prompt_items }
      format.json { render json: json_items }
    end
  end

  private
    def render_prompt_items
      @items =
        if params[:campfire_id].present?
          campfire = visible_recordings.of_tool("Campfire").find(params[:campfire_id])
          [ canal_prompt_item(campfire.bucket.members) ] + chat_room_items(campfire.bucket.members)
        elsif params[:ping_id].present?
          conversation = current_hub.ping_conversations
                                    .joins(:ping_participants)
                                    .where(ping_participants: { user_id: Current.user.id })
                                    .find(params[:ping_id])
          chat_room_items(conversation.participants)
        elsif params[:project_id].present?
          project_room_items(visible_project!(params[:project_id]))
        else
          (Current.hub.users.par_nom.map { |u| person_prompt_item(u, insert: u.handle) } +
           Current.hub.groups.order(:name).map { |g| group_prompt_item(g) })
            .sort_by { |i| i[:name].to_s.downcase }
        end
      render :index, layout: false
    end

    # #798 — la pièce d'un CHAT (salon ou ping) : ses personnes, et les GROUPES du
    # hub qui y ont au moins un membre. Un groupe cité ne fait entrer personne :
    # il prévient ceux de ses membres qui étaient déjà là (`MentionScan` applique
    # exactement la même borne au publish). D'où le compte affiché — celui des
    # JOIGNABLES ici, pas l'effectif total du groupe : annoncer « (12) » dans un
    # salon où trois d'entre eux seulement entendront serait un mensonge de neuf
    # personnes. Un groupe sans personne joignable n'est pas offert : le citer ne
    # préviendrait personne.
    #
    # La personne s'insère par son NOM (ce que `MentionScan` résout), le groupe
    # par son HANDLE (ce que `MentionParser#group_users` résout) — deux
    # vocabulaires, parce que ce sont deux résolveurs.
    def chat_room_items(people)
      joignables = people.to_a
      items = joignables.sort_by { |u| u.composed_name.to_s.downcase } # #1063
                        .map { |u| person_prompt_item(u, insert: chat_handle_for(u)) }
      items += Current.hub.groups.order(:name).filter_map do |group|
        dans_la_piece = group.users.to_a & joignables
        group_prompt_item(group, count: dans_la_piece.size) unless dans_la_piece.empty?
      end
      items.sort_by { |i| i[:name].to_s.downcase }
    end

    # La pièce du PROJET (bug + décision Michael 2026-08-19, « révélation à la
    # frappe ») — source `remote-filtering` : rechargée à chaque frappe avec
    # `?filter=`. Au repos (filtre vide), le menu ne montre QUE les membres du
    # projet — c'est eux qu'on cite quasi toujours. La frappe RÉVÈLE le reste :
    # en `all_access`, un membre du hub hors projet apparaît dès que le filtre
    # le trouve (étiqueté « hors projet » — il peut voir, donc être cité), et
    # les groupes du hub avec. En `invite_only`, rien ne se révèle au-delà des
    # membres : citer quelqu'un qui ne peut pas OUVRIR le recording n'a pas de
    # destinataire — et le publish (`MentionParser` bornée par
    # `Project#mentionable_users`) applique exactement la même pièce.
    def project_room_items(project)
      filter = params[:filter].to_s.strip.downcase
      members = project.members.to_a
      people = members.select { |u| filter.blank? || person_matches?(u, filter) }
                      .map { |u| person_prompt_item(u, insert: u.handle) }

      if filter.present? && project.access == "all_access"
        outsiders = (Current.hub.users.to_a - members)
                      .select { |u| person_matches?(u, filter) }
                      .map { |u| person_prompt_item(u, insert: u.handle).merge(tag: t("ui.mention_hors_projet")) }
        groups = Current.hub.groups.to_a
                   .select { |g| "#{g.name} #{g.handle}".downcase.include?(filter) }
                   .map { |g| group_prompt_item(g) }
        people += outsiders + groups
      elsif filter.present?
        # invite_only : les groupes restent offerts, bornés aux JOIGNABLES.
        groups = Current.hub.groups.to_a
                   .select { |g| "#{g.name} #{g.handle}".downcase.include?(filter) }
                   .filter_map { |g| joignables = g.users.to_a & members
                                     group_prompt_item(g, count: joignables.size) unless joignables.empty? }
        people += groups
      end
      people.sort_by { |i| i[:name].to_s.downcase }
    end

    # « @canal » (2026-10-26, façon Slack @channel) — en tête du menu d'un
    # salon : il prévient tous les membres du canal (`CampfireLine::CANAL`).
    # Le compte est celui des personnes joignables, hors IA.
    def canal_prompt_item(members)
      { name: "@canal", insert: "canal", search: "canal channel #{t('ui.mention_canal')}",
        count: members.to_a.count { |u| !u.ai? }, tag: t("ui.mention_canal") }
    end

    def person_matches?(user, filter)
      "#{user.display_name} #{user.handle} #{user.email_address}".downcase.include?(filter)
    end

    # Le nom que MentionScan résout. #1063 : le PRÉNOM d'abord — les @mentions
    # passent au prénom (arbitrage explicite de Michael, non retenu dans les trois
    # exceptions), et `MentionScan#mention_handles` reconnaît les deux formes. Le
    # repli descend au nom complet puis à la partie locale de l'email (le filet du
    # scan pour un invité sans nom — même règle, même ordre qu'avant).
    def chat_handle_for(user)
      user.first_name.to_s.strip.presence || user.composed_name || user.email_address.split("@").first
    end

    def person_prompt_item(user, insert:)
      { name: user.display_name, insert: insert,
        search: "#{user.display_name} #{user.handle}", user: user }
    end

    def group_prompt_item(group, count: nil)
      { name: group.name, insert: group.handle,
        search: "#{group.name} #{group.handle}",
        count: count || group.group_memberships.count }
    end

    # Le projet demandé, seulement s'il est OUVRABLE par l'utilisateur courant
    # (la règle d'accès de partout : all_access, membre, ou admin du hub) —
    # sinon la source énumérerait le roster d'un projet dont on ignore
    # l'existence. 404, comme un recording invisible.
    def visible_project!(id)
      project = current_hub.projects.find(id)
      raise ActiveRecord::RecordNotFound unless project.access == "all_access" ||
        project.members.exists?(Current.user.id) || current_membership&.admin?
      project
    end

    def json_items
      q = params[:q].to_s.strip.downcase
      like = "%#{ActiveRecord::Base.sanitize_sql_like(q)}%"

      people = Current.hub.users
      groups = Current.hub.groups
      if q.present?
        people = people.nom_ou_email_like(like) # #1063 — nom composé, insensible à la casse (ILIKE)
        groups = groups.where("LOWER(groups.name) LIKE :l", l: like)
      end

      # Basecamp (art. 1086) renders ONE alphabetical list mixing people and
      # groups (« Accounting (4) », « Alex Zhang », « C-suite (4) », …) — groups
      # are interleaved, not appended after the people.
      (people.par_nom.limit(SUGGESTION_LIMIT).map { |u| person_item(u) } +
       groups.order(:name).limit(SUGGESTION_LIMIT).map { |g| group_item(g) })
        .sort_by { |i| i[:name].to_s.downcase }
    end

    def person_item(user)
      { type: "person", handle: user.handle, name: user.display_name,
        avatar_url: nil, initial: initial_for(user.display_name) }
    end

    def group_item(group)
      { type: "group", handle: group.handle, name: group.name,
        count: group.group_memberships.count,
        avatar_url: nil, initial: initial_for(group.name) }
    end

    def initial_for(str)
      str.to_s.strip.first&.upcase
    end
end
