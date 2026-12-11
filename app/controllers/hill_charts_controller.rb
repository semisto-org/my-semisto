class HillChartsController < ApplicationController
  before_action :require_hub

  # The update composer (ISC-139/140): drag the dots + a rich note + a notify
  # selector + "Save this update" / "Cancel". Rendered in a Turbo Frame.
  def composer
    @todoset = find_todoset
    # Direct (hors cadre Turbo) : la page React de la colline, où « Mettre à jour » ouvre le même composeur
    # (glisser ou régler les points, une note, « qui est prévenu »). Dans le cadre `hill_composer`, la v1 reste servie.
    return if redirige_outil_vers_react(@todoset)

    @lists = tracked_lists(@todoset)
    @members = @todoset.bucket.assignable_users # ISC-140 "Everyone I select…"
  end

  # "Save this update" (ISC-139/140/141) — persist each tracked list's dragged
  # position, then record one timestamped snapshot of the whole hill, then fan
  # out a calm notification according to the chosen "notify…" option.
  def create
    @todoset = find_todoset
    # Parité interface ↔ API — positions, instantané, trace et « qui est
    # prévenu » vivent au modèle (`HillChartSnapshot.record!`).
    HillChartSnapshot.record!(@todoset, actor: Current.user, dragged: position_params, note: params[:note],
                                        notify: params[:notify], notify_user_ids: params[:notify_user_ids])

    redirect_to todoset_path(@todoset), notice: t("flash.hill_charts.updated")
  end

  # ISC-889 — « Paramètres du hill chart », la porte que le ••• de la page
  # ouvre. Ce que cet écran contient est exactement ce qui EXISTE aujourd'hui
  # comme réglage : **quelles listes sont suivies**. Le suivi vivait au menu de
  # chaque liste, une liste à la fois ; sur un outil qui en porte huit, décider
  # « qui est sur la colline » demandait huit menus. Rien d'autre n'est inventé
  # ici : la couleur d'un point est attribuée par le modèle et se lit, elle ne
  # se choisit pas — personne ne l'a demandé.
  def settings
    @todoset = find_todoset
    # Les réglages (quelles listes sont suivies) sont une section de la page React de la
    # colline (`RedirectionReact`), sauf pour une session Academy ou un outil éteint.
    return if redirige_recording_vers_react(@todoset)

    @lists = @todoset.children.where(recordable_type: "Todolist").without_loose_todolist
                     .active.order(:position, :created_at)
  end

  # "See history" → the "Hill Chart Progress" page (ISC-142): snapshots grouped
  # by date header, each with author/timestamp, the full snapshot of points,
  # a "Discuss" button and a ••• menu.
  def history
    @todoset = find_todoset
    # L'historique est une section de la page React de la colline (`RedirectionReact`), sauf pour
    # une session Academy ou un outil éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@todoset)

    @snapshots = @todoset.children.where(recordable_type: "HillChartSnapshot")
                         .active.includes(:creator)
                         .order(created_at: :desc)
    # Resolve every list ever plotted (even since-untracked) for faithful history.
    @lists_by_id = @todoset.children.where(recordable_type: "Todolist").index_by(&:id)
  end

  private

  def find_todoset
    set = visible_recording!("Todoset", params[:todoset_id])
    raise ActiveRecord::RecordNotFound unless set.recordable_type == "Todoset"
    set
  end

  def tracked_lists(set) = HillChartSnapshot.tracked_lists(set)

  # { "<todolist_recording_id>" => "0".."100" }
  def position_params
    raw = params[:positions]
    return {} if raw.blank?
    raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
  end
end
