module Api
  module V1
    # Les slides d'un point (Michael, 2026-12-17), nestées sous le point de
    # l'ordre du jour, lui-même sous le recording de l'événement. Une ressource
    # SINGULIÈRE : un point a au plus un jeu de slides.
    #
    #   PUT    …/slides             joindre ou remplacer (signed_ids, page_count)
    #   DELETE …/slides             retirer
    #   PATCH  …/slides/position    la slide courante de toute la réunion (index)
    #   PUT    …/slides/projection  je projette ; DELETE : je ne projette plus
    #
    # La lecture suit la visibilité du recording ; l'écriture, l'appartenance au
    # projet (`ProjectWriteGuarded`, 403 read_only_project).
    class AgendaSlidesController < BaseController
      before_action { require_scope!(:projecto) }
      include MeetingModeGuarded

      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content)
      end

      def show
        render json: { slides: deck && serialize(deck) }
      end

      def update
        ids = Array(params.require(:signed_ids)).compact_blank.map(&:to_s).uniq
        blobs = ids.map { |id| ApiDirectUpload.blob_for!(id, user: Current.user, hub: Current.hub) }
        jeu = deck || item.build_slide_deck(uploaded_by: Current.user)
        jeu.replace!(blobs: blobs, page_count: params[:page_count], by: Current.user)
        render json: { slides: serialize(jeu.reload) }
      end

      def destroy
        deck&.destroy!
        head :no_content
      end

      def position
        render json: { slides: serialize(trouve.move_to!(params.require(:index), by: Current.user)) }
      end

      def project
        trouve.project!(by: Current.user)
        render json: { slides: serialize(trouve) }
      end

      def stop_projecting
        trouve.stop_projecting!
        render json: { slides: serialize(trouve) }
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def item = @item ||= entry.agenda_items.find(params[:agenda_item_id])
      def deck = item.slide_deck
      def trouve = deck || raise(ActiveRecord::RecordNotFound)

      def serialize(d) = AgendaSlideDeckResource.new(d).to_h
    end
  end
end
