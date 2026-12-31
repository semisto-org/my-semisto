class MessageBoardsController < ApplicationController
  before_action :require_hub

  # Les trois tris de Basecamp, relevés dans leur « Sort by… » le 2026-08-01 :
  # Newest post · Latest comment · Alphabetically (A-Z). Le deuxième est le plus
  # utile et c'est celui qu'on n'avait pas : il répond à « quel fil est vivant »,
  # pas à « qu'a-t-on écrit en dernier ».
  SORTS = MessageBoardSort::SORTS

  def show
    @board = visible_recording!("MessageBoard", params[:id])
    scope = @board.children.where(recordable_type: "Message").active

    # 1075 — filtre par catégorie. Depuis le 2026-08-01 les catégories sont un
    # RÉFÉRENTIEL de projet (MessageCategory) et non plus les valeurs libres
    # relevées sur les messages : « Annonce » et « annonces » en faisaient deux,
    # aucune ne pouvait être renommée, et rien ne portait d'emoji.
    MessageCategory.seed_defaults!(@board.bucket)
    @categories = MessageCategory.where(bucket: @board.bucket).ordered.to_a
    @current_category = @categories.find { |c| c.id.to_s == params[:category].to_s }
    @q = params[:q].to_s.strip.presence
    @sort = SORTS.include?(params[:sort]) ? params[:sort] : "newest"

    # Le tableau vit dans l'app React (`ReactRedirect`) avec son tri, son filtre et sa catégorie : ceux que la
    # garde vient de BORNER (un tri inconnu, une catégorie d'un autre projet ne voyagent pas), jamais ceux de la
    # requête. Restent servis : une session Academy, un outil éteint, la prise d'identité et `?ancienne=1` (la page
    # v1 que mesurent les sondes des lentilles et les bancs).
    return if redirects_tool_to_react(@board, q: @q, sort: (@sort == "newest" ? nil : @sort), category: @current_category&.id)

    if @current_category
      scope = scope.where(recordable_id: Message.where(message_category_id: @current_category.id).select(:id))
    end

    # « Filter… » de Basecamp — un filtre de VUE : il réduit ce que la liste
    # montre, il ne cherche pas dans le hub (ça, c'est la recherche globale).
    # Réutilise le scope `search` de la spine, qui couvre le titre ET le corps :
    # personne ne se souvient du titre d'un message, on se souvient d'une phrase.
    # Passé en sous-requête plutôt qu'en jointure, sinon le `DISTINCT` du scope
    # se disputerait avec le tri « dernier commentaire », qui trie sur une
    # expression absente du SELECT.
    scope = scope.where(id: Recording.search(@q).select(:id)) if @q

    # ISC-14 — les épinglés vivent dans LEUR section en tête (≤10, tri par
    # ancienneté d'épinglage), retirés du flux — une liste, deux régions,
    # jamais un doublon. Les filtres (catégorie, recherche) s'appliquent aux
    # deux régions : filtrer, c'est filtrer tout l'écran.
    pinned_ids = Message.where.not(pinned_at: nil).select(:id)
    @pinned = scope.where(recordable_id: pinned_ids).includes(:recordable, :creator)
                   .sort_by { |r| r.recordable.pinned_at }
    @messages = sorted(scope.where.not(recordable_id: pinned_ids))
  end

  private

  def sorted(scope) = MessageBoardSort.sort_rows(scope, @sort)
end
