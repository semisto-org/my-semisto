module Api
  module V1
    # Parité interface ↔ API (2026-10-05) — la base des gestes de l'outil
    # « Formation » d'un projet `kind: academy` : tarifs, inscriptions, paiements,
    # packs, présences, documents.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN, pas celle de la lentille. Ces gestes vivent
    # côté web dans Projecto (`ParticipantsController`, `ParticipantLists::*`,
    # `TrainingDocumentsController`…), gardés par l'appartenance au PROJET et
    # SANS aucun `InterfaceGrant` (ISC-838/850, règle Michael du 2026-09-01 : un
    # coordinateur n'a pas à porter `academio` pour gérer SA formation). L'API
    # suit donc la spine : scope `projecto` (= membre du hub), résolution par
    # `openable_recordings` (404 pour tout ce qu'on n'a pas le droit d'ouvrir),
    # puis `ensure_writable!` sur le projet — 403 `read_only_project` pour qui ne
    # fait que LIRE la formation (ISC-1072). Le refus est explicite ici parce que
    # plusieurs de ces écritures (Payment, PaymentPlan, Contact) ne traversent
    # pas la garde de spine du modèle.
    class TrainingToolController < BaseController
      before_action -> { require_scope!(:projecto) }

      private

      # La ParticipantList (racine de l'outil) d'une formation, par son id de
      # RECORDING. `academy_only` : les sous-pages Présences/Packs/Documents
      # n'existent que pour une activité `kind: academy` (comme à l'écran).
      def find_list!(id, academy_only: false)
        list = openable_recordings.where(recordable_type: "ParticipantList").find(id)
        raise ActiveRecord::RecordNotFound if academy_only && !list.bucket.academy?

        ensure_writable!(list.bucket)
        list
      end

      # Un recording d'un type donné, ouvert au porteur du jeton, dans un projet
      # où il ÉCRIT.
      def find_writable!(type, id)
        recording = openable_recordings.where(recordable_type: type).find(id)
        ensure_writable!(recording.bucket)
        recording
      end

      # Un recording ACTIF de cette activité (`visible_recordings`, comme les
      # sous-pages web) — l'anti-fuite inter-activités : un id d'une autre
      # formation tombe en 404.
      def in_activity!(activity, type, id)
        visible_recordings.active.where(recordable_type: type, bucket_id: activity.id).find(id)
      end

      def ensure_writable!(project)
        raise Project::ReadOnlyAccess, project unless project&.writable_by?(Current.user)
      end

      def serialize_participant(recording)
        participant = recording.recordable
        {
          recording_id: recording.id, id: participant.id, title: recording.title,
          contact_id: participant.contact_id, status: participant.status, source: participant.source,
          participant_category_id: participant.participant_category_id,
          carpooling: participant.carpooling, departure_city: participant.departure_city,
          departure_postal_code: participant.departure_postal_code,
          departure_country: participant.departure_country, photo_consent: participant.photo_consent,
          internal_note: participant.internal_note.to_plain_text,
          expected_cents: participant.expected_cents, paid_cents: participant.paid_cents,
          promo_code: participant.promo_code&.code, discount_cents: participant.discount_cents,
          registration_question: participant.registration_question,
          registration_answer: participant.registration_answer,
          referral_channels: participant.referral_channels, referral_other: participant.referral_other
        }
      end

      def serialize_payment(payment)
        {
          id: payment.id, participant_id: payment.participant_id, kind: payment.kind,
          status: payment.status, amount_cents: payment.amount_cents, created_at: payment.created_at
        }
      end
    end
  end
end
