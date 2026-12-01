module Api
  module V1
    module ParticipantLists
      # Parité — les PACKS d'une formation, jumeaux de
      # `ParticipantLists::TrainingPacksController` : poser un pack (nom, prix et
      # ACOMPTE en euros — `TrainingPack.add_to!`) et le corriger, composition
      # comprise (`TrainingPack#update_from!`, qui n'écrit que ce qui est envoyé,
      # #975).
      #
      # Ce qui n'est PAS ici existe déjà : retirer un pack = `DELETE
      # /recordings/{id}` (corbeille de la spine, comme l'écran) ; poser ou retirer
      # la sélection d'un participant = `/academio/registration_packs`.
      class TrainingPacksController < TrainingToolController
        before_action { @list = find_list!(params[:participant_list_id], academy_only: true) }

        def create
          recording = TrainingPack.add_to!(@list, creator: Current.user, attributes: pack_params)
          render json: { training_pack: serialize(recording) }, status: :created
        end

        # `items` = { "<participant_category_id>" => quantité } — l'id du TARIF
        # (recordable), comme le formulaire ; 0 retire le tarif du pack.
        def update
          recording = in_activity!(@list.bucket, "TrainingPack", params[:id])
          recording.recordable.update_from!(pack_params, items: items_param)
          render json: { training_pack: serialize(recording.reload) }
        end

        private

        def pack_params = params.permit(*TrainingPack::EDITABLE_FIELDS)

        def items_param
          raw = params[:items]
          raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw
        end

        def serialize(recording)
          pack = recording.recordable
          {
            recording_id: recording.id, id: pack.id, name: pack.name,
            price_cents: pack.price_cents, deposit_cents: pack.deposit_cents,
            items: pack.training_pack_items.map { |i| { participant_category_id: i.participant_category_id, quantity: i.quantity } }
          }
        end
      end
    end
  end
end
