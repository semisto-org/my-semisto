# #742 — « Mon activité » (leur « My Activity »), le tray de la My Bar et sa
# page complète. Demande Michael du 2026-08-19, capture de son Basecamp à
# l'appui.
#
# Le moteur existait déjà : `Event.visible_to` honore l'accès projet en SQL, et
# `ActivityDays` porte le filtre texte, le groupement par jour, les marqueurs de
# silence et le repli par sujet. Ce contrôleur ne fait qu'une chose de plus —
# borner le fil à MOI. C'est ce qui manquait, et c'est aussi ce qui rendait le
# libellé « Mon activité » du menu avatar MENSONGER : il pointait `activity_path`,
# le fil du hub entier.
class MyActivityController < ApplicationController
  include ActivityDays
  include EventCursor # #802 — pagination par curseur

  before_action :require_hub

  # La page complète : la cible de « Voir tout », du menu avatar et de ⇧Y.
  def index
    @q = params[:q].to_s.strip
    @events = mes_evenements(PAGE_LIMIT)
    @days = build_days(@events, fold_creations: true)
    @next_cursor = next_event_cursor(@events, PAGE_LIMIT)
    @next_url = @next_cursor && my_activity_page_path(event_cursor_params(@next_cursor, q: @q))
  end

  # #802 — la TRANCHE suivante, dans le cadre paresseux posé par la précédente.
  # Le fil de « Mon activité » était borné à 100 événements sans suite : au-delà,
  # sa propre activité devenait inaccessible à qui travaille beaucoup.
  def page
    @q = params[:q].to_s.strip
    @events = mes_evenements(PAGE_LIMIT, cursor: true)
    @days = build_days(@events, fold_creations: true)
    @continuation = continuation_of?(@days)
    @next_cursor = next_event_cursor(@events, PAGE_LIMIT)
    @next_url = @next_cursor && my_activity_page_path(event_cursor_params(@next_cursor, q: @q))
    @frame_id = "mon-activite-suite-#{params[:cursor_id]}"
    render layout: false
  end

  # Le panneau ancré à la barre du bas. Même matière que `index`, coupée court :
  # un panneau se lit d'un coup d'œil, la page complète est derrière « Voir tout ».
  def tray
    @q = params[:q].to_s.strip
    @days = build_days(mes_evenements(TRAY_LIMIT), fold_creations: true)
    render layout: false
  end

  private

  PAGE_LIMIT = 100
  TRAY_LIMIT = 25

  # MES événements, dans le hub courant, l'accès projet honoré. `visible_to`
  # d'abord et pas seulement `actor` : un projet `invite_only` que j'ai quitté
  # garde mes anciens événements, et les relire serait une porte dérobée vers un
  # projet dont je n'ai plus la clé.
  def mes_evenements(limite, cursor: false)
    scope = Event.visible_to(Current.user, current_hub).where(actor_id: Current.user.id)
    scope = scope.where(FILTER_SQL, q: "%#{Event.sanitize_sql_like(@q)}%") if @q.present?
    # #802 — le curseur vient APRÈS les filtres : la suite d'un fil filtré doit
    # être la suite de CE fil-là.
    scope = after_event_cursor(scope) if cursor
    # `id` en second critère de tri : deux événements de la même microseconde
    # (une fournée créée dans la même transaction) doivent avoir un ordre STABLE,
    # sinon la frontière entre deux tranches en perd un.
    scope.includes(:actor, :bucket, target: :recordable)
         .order(created_at: :desc, id: :desc).limit(limite).to_a
  end
end
