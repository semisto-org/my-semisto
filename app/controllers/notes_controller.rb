# « Mes notes », le bloc-notes personnel de la barre du bas (parité Basecamp).
#
# Le panneau EST l'éditeur, sauvegardé en continu pendant la frappe. Depuis le
# 2026-11-04 (demande de Mohammad), une personne a PLUSIEURS notes, en onglets
# au-dessus de la barre d'outils : on les crée, les renomme, les supprime (avec
# confirmation) et on les réordonne en les glissant.
#
# Portes :
#   - tray / show : le panneau ancré et la page pleine. `?tab=ID` choisit
#     l'onglet ; sans lui, on rouvre le dernier consulté (session), sinon le
#     premier. Les onglets naviguent dans la frame `notes-pad`, commune aux deux.
#   - update : l'auto-save du contenu (204, le pad est déjà à l'écran) OU le
#     renommage (formulaire de l'onglet, redirection vers le panneau).
#     Sans `:id`, il vise le premier onglet (ancien chemin, gardé).
#   - create / destroy : redirigent vers le panneau, que la frame redessine.
#   - move : le glisser-déposer, 204.
class NotesController < ApplicationController
  before_action :require_hub
  before_action :set_tabs, only: [ :show, :tray ], if: -> { action_name == "tray" || params[:ancienne].present? }
  before_action :set_note, only: [ :update, :destroy, :move ]

  # La page pleine vit en React (`/app/notes`) : cases à cocher, pièces jointes,
  # tableaux et surlignage s'y modifient. Le panneau ancré à la barre du bas
  # (`tray`) reste ici, et `?ancienne=1` garde la page v1 pour la note que
  # l'éditeur de l'app ne sait pas garder (`Note#editable_in_app?` faux).
  def show
    return if params[:ancienne].present?

    tab = params[:tab].to_s[/\A\d+\z/]
    redirect_to(tab ? "/app/notes?tab=#{tab}" : "/app/notes")
  end

  # Le panneau ancré à la barre du bas.
  def tray
    render layout: false
  end

  def create
    note = Note.add_tab!(Current.user, current_hub, title: t("my_bar.notes_new_tab"))
    remember(note)
    redirect_to my_notes_tray_path(tab: note.id, rename: 1), status: :see_other
  end

  def update
    attrs = params.require(:note).permit(:body, :title)
    if attrs.key?(:title)
      title = attrs[:title].to_s.squish.first(Note::TITLE_MAX)
      @note.update!(title:) if title.present?
      remember(@note)
      redirect_to my_notes_tray_path(tab: @note.id), status: :see_other
    else
      @note.update!(body: attrs[:body])
      head :no_content
    end
  end

  # La dernière note ne se supprime pas : le panneau a toujours un onglet. Le
  # bouton n'est d'ailleurs pas proposé quand il n'en reste qu'un.
  def destroy
    @note.destroy! if my_notes.where.not(id: @note.id).exists?
    session.delete(:notes_tab) if session[:notes_tab] == @note.id
    redirect_to my_notes_tray_path, status: :see_other
  end

  def move
    @note.move_to!(params.require(:position))
    head :no_content
  end

  private

  def my_notes
    Note.where(user: Current.user, hub: current_hub)
  end

  def set_tabs
    @tabs = Note.tabs_for(Current.user, current_hub)
    wanted = params[:tab].presence || session[:notes_tab]
    @pad = @tabs.find { |tab| tab.id.to_s == wanted.to_s } || @tabs.first
    remember(@pad) if params[:tab].present?
    @rename = params[:rename].present?
  end

  def set_note
    @note = params[:id] ? my_notes.find(params[:id]) : Note.pad_for(Current.user, current_hub)
  end

  def remember(note)
    session[:notes_tab] = note.id
  end
end
