# « Use a to-do list template… » — depuis un todoset, choisir un modèle et le
# déposer. Le choix est un écran (leur `template_library/copies/new`), la dépose
# un POST.
class TodolistTemplateCopiesController < ApplicationController
  before_action :require_hub

  def new
    @todoset = visible_recording!("Todoset", params[:todoset_id])
    # Le choix du modèle vit dans l'app React (`RedirectionReact`), sauf pour une session
    # Academy ou un outil Tâches éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@todoset)

    @templates = current_hub.todolist_templates.ordered.includes(:items)
  end

  def create
    @todoset = visible_recording!("Todoset", params[:todoset_id])
    template = current_hub.todolist_templates.find(params[:template_id])
    # #811 — la date d'ancrage. Une saisie illisible retombe sur aujourd'hui
    # plutôt que de refuser la dépose : le modèle reste utile même mal daté.
    liste = template.instantiate!(todoset: @todoset, actor: Current.user, anchor: parse_anchor(params[:anchor]))

    redirect_to todoset_path(@todoset),
                notice: t("ui.template_used", name: template.name, count: liste.children.count)
  end

  private

  def parse_anchor(valeur)
    Date.parse(valeur.to_s)
  rescue ArgumentError, TypeError
    Date.current
  end
end
