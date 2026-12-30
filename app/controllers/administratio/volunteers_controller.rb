# Administratio — les VOLONTAIRES (audit comptable 2026-10-20, priorité 8) : la
# liste nominative annuelle des défraiements, confrontée au barème légal
# (`BaremeVolontariat`), et son export CSV. L'année est celle de l'exercice de
# la barre (les plafonds sont annuels, par année civile). Le calcul vit dans
# `VolontariatAnnuel`.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, kilomètres et montants totalisés en pied ; une personne s'ouvre
# dans le panneau latéral (`show`), avec chacun de ses défraiements.
class Administratio::VolunteersController < Administratio::BaseController
  include Administratio::DrawerEditing

  before_action :charger_liste

  def index
    respond_to do |format|
      # L'écran est en React (`/app/administration/volunteers`) : la structure et
      # l'année sont celles que `charger_liste` a retenues ; une personne qui n'est
      # pas dans la liste visible de la personne connectée n'ouvre rien.
      format.html do
        personne = params[:piece].presence if @list.rows.any? { |row| row.key == params[:piece] }
        redirige_vers_react(structure_id: @filter_structure&.id, fiscal_year: @year, record: personne)
      end
      format.csv do
        send_data "﻿#{@list.to_csv}", type: "text/csv; charset=utf-8",
                                          filename: "defraiements-volontaires-#{@year}.csv"
      end
    end
  end

  # Une personne et ses défraiements de l'année, dans le panneau ; hors
  # panneau, la liste la rouvre (`?piece=`).
  def show
    @row = @list.rows.find { |row| row.key == params[:key].to_s }
    return redirect_to administratio_volunteers_path(structure_id: @filter_structure&.id) unless @row
    redirect_to administratio_volunteers_path(piece: @row.key, structure_id: @filter_structure&.id) unless drawer_request?
  end

  private

  def charger_liste
    set_structure_filter
    @exercice_lu = true
    @year = exercice_annee || Date.current.year
    @admin = current_membership&.admin?
    @list = VolontariatAnnuel.new(current_hub, @year, structure: @filter_structure,
                                                      claims: MileageClaim.visible_to(Current.user, current_hub),
                                                      allowances: @admin ? current_hub.volunteer_allowances : current_hub.volunteer_allowances.where(user: Current.user))
  end
end
