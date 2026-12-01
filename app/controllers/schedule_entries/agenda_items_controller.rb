module ScheduleEntries
  # ISC-811 (T2 Réunions, #997) — l'ordre du jour d'un événement, sans jamais
  # quitter la page : ajout inline, édition dans le cadre de la ligne, drag pour
  # réordonner, suppression confirmée. Chaque réponse rejoue la SECTION (liste +
  # total) chez l'acteur ; le modèle diffuse la même chose chez les autres (D6).
  #
  # La garde organisateurs (D2) vit AU MODÈLE (`AgendaItem`) : ici on ne fait
  # que la TRADUIRE — un POST forgé par un non-organisateur remonte
  # `AgendaItem::NotOrganizer` et repart en 403, jamais en 500. Les écrans,
  # eux, ne montrent même pas les affordances (le prédicat du modèle décide).
  class AgendaItemsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from AgendaItem::NotOrganizer, with: :organisateurs_seulement
    # ISC-1260 (#1255) — hors mode réunion, l'ODJ n'est ni rendu ni écrivable.
    # L'affordance a disparu de la fiche ; ceci attrape le POST forgé.
    rescue_from ScheduleEntry::NotAMeeting, with: :pas_une_reunion

    def create
      item = @entry.agenda_items.new(item_params)
      item.position = (@entry.agenda_items.maximum(:position) || -1) + 1
      if item.save
        rejouer_section(formulaire: AgendaItem.new(kind: item.kind), ajoute: item)
      else
        rejouer_formulaire(item, status: :unprocessable_content)
      end
    end

    # La ligne seule, dans son cadre — la porte de sortie du mode édition
    # (« Annuler » recharge le cadre sans toucher au reste de la page).
    def show
      @item = @entry.agenda_items.find(params[:id])
    end

    def edit
      @item = @entry.agenda_items.find(params[:id])
      # Le formulaire d'édition est une affordance d'organisateur : un lecteur
      # qui forge l'URL n'obtient rien à soumettre (la garde du modèle
      # refuserait de toute façon l'écriture).
      organisateurs_seulement unless @entry.agenda_editable_by?(Current.user)
    end

    def update
      item = @entry.agenda_items.find(params[:id])
      if item.update(item_params)
        rejouer_section
      else
        @item = item
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      @entry.agenda_items.find(params[:id]).destroy!
      rejouer_section
    end

    # Le drag ne fait que réécrire les positions : l'ordre complet est relu du
    # DOM vivant (patron todos#reorder), jamais deviné côté serveur. La garde
    # passe dans CHAQUE update! du modèle.
    def reorder
      AgendaItem.reorder!(@entry, reorder_params)
      head :no_content
    end

    # ISC-1062 (#1168) — marquer un point « traité », et le rouvrir. La réponse
    # est un 204 : le nouvel état revient par la DIFFUSION du modèle, chez tout
    # le monde et chez l'acteur compris — même mécanique que l'avancement du
    # point courant (T3), et c'est elle qui rend la section cohérente pour les
    # autres organisateurs présents dans la salle.
    def cover
      @entry.agenda_items.find(params[:id]).cover!(Current.user)
      head :no_content
    rescue ArgumentError
      head :unprocessable_content
    end

    def uncover
      @entry.agenda_items.find(params[:id]).uncover!(Current.user)
      head :no_content
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def item_params
      # `:description` (#1254) — le descriptif riche, écrit à la préparation. Du
      # vide habillé (`<p><br></p>`, ce que l'éditeur envoie même replié) ne crée
      # rien : la normalisation vit au MODÈLE, pas ici.
      params.require(:agenda_item).permit(:kind, :title, :owner_id, :duration_minutes, :description)
    end

    def reorder_params
      params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
    end

    def organisateurs_seulement = head(:forbidden)
    def pas_une_reunion = head(:unprocessable_content)

    # La réponse de l'acteur : la section rejouée (liste + total), et le
    # formulaire d'ajout remis à neuf après une création réussie. Les AUTRES
    # viewers reçoivent la même liste par la diffusion du modèle.
    def rejouer_section(formulaire: nil, ajoute: nil)
      # `update` comme la diffusion du modèle : le partial ne porte pas le div
      # cible, un `replace` ferait disparaître l'id du DOM.
      streams = [ turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@entry, :agenda_stream),
        partial: "schedule_entries/agenda_items/stream", locals: { entry: @entry }
      ) ]
      if formulaire
        streams << turbo_stream.replace(
          ActionView::RecordIdentifier.dom_id(@entry, :agenda_form),
          partial: "schedule_entries/agenda_items/form",
          locals: { entry: @entry, recording: @recording, item: formulaire, added: ajoute }
        )
      end
      render turbo_stream: streams
    end

    # Une création invalide (point sans titre…) rejoue le FORMULAIRE avec ses
    # erreurs, la liste ne bouge pas.
    def rejouer_formulaire(item, status:)
      render turbo_stream: turbo_stream.replace(
        ActionView::RecordIdentifier.dom_id(@entry, :agenda_form),
        partial: "schedule_entries/agenda_items/form",
        locals: { entry: @entry, recording: @recording, item: item }
      ), status: status
    end
  end
end
