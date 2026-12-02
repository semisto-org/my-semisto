module Api
  module V1
    module ParticipantLists
      # Parité — les PACKS d'une formation, jumeaux de
      # `ParticipantLists::TrainingPacksController` : poser un pack (nom, prix et
      # ACOMPTE en euros — `TrainingPack.add_to!`) et le corriger, composition
      # comprise (`TrainingPack#update_from!`, qui n'écrit que ce qui est envoyé,
      # #975).
      #
      # 2026-12-02, v2 : la composition se pose dès la création (`items`, comme
      # le formulaire « Nombre de personnes »), le pack se supprime (corbeille du
      # projet) et la sélection d'un participant se pose ou se retire ICI, sous
      # la garde de l'outil comme à l'écran. `/academio/registration_packs`
      # demande la lentille `academio`, que l'écran ne demande pas (ISC-838).
      class TrainingPacksController < TrainingToolController
        before_action { @list = find_list!(params[:participant_list_id], academy_only: true) }

        def create
          recording = TrainingPack.transaction do
            TrainingPack.add_to!(@list, creator: Current.user, attributes: pack_params).tap do |rec|
              rec.recordable.sync_items!(items_param)
            end
          end
          render json: { training_pack: serialize(recording.reload) }, status: :created
        end

        # `items` = { "<participant_category_id>" => quantité } — l'id du TARIF
        # (recordable), comme le formulaire ; 0 retire le tarif du pack.
        def update
          recording = in_activity!(@list.bucket, "TrainingPack", params[:id])
          recording.recordable.update_from!(pack_params, items: items_param)
          render json: { training_pack: serialize(recording.reload) }
        end

        # Le pack part à la corbeille du projet, comme à l'écran.
        def destroy
          recording = in_activity!(@list.bucket, "TrainingPack", params[:id])
          recording.trash!
          render json: { trashed: true, recording_id: recording.id }
        end

        # Le participant (id de RECORDING, inscription vivante de cette session)
        # prend le pack : la recette est engagée au prix du pack.
        def add_selection
          pack = in_activity!(@list.bucket, "TrainingPack", params[:id]).recordable
          participant = in_activity!(@list.bucket, "Participant", params.require(:participant_id)).recordable
          selection = participant.registration_packs.create!(training_pack: pack)
          render json: { registration_pack: { id: selection.id, participant_id: participant.id, training_pack_id: pack.id,
                                              price_cents: selection.price_cents, quantity: selection.quantity } },
                 status: :created
        end

        def remove_selection
          pack = in_activity!(@list.bucket, "TrainingPack", params[:id]).recordable
          pack.registration_packs.find(params[:registration_pack_id]).destroy!
          render json: { removed: true }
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
