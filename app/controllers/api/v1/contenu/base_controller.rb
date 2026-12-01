module Api
  module V1
    module Contenu
      # Parité interface ↔ API (MCP, 2026-10-05) — domaine « contenu » : les
      # gestes d'écran des outils (messages, documents, coffres, tâches, cartes,
      # check-ins, brouillons…) qui n'avaient pas de porte par jeton.
      #
      # LA RÈGLE DU DOMAINE : chaque action appelle la MÊME méthode de modèle que
      # le contrôleur web — jamais une écriture recopiée. Quand la logique vivait
      # dans le contrôleur web, elle est descendue au modèle et les deux portes
      # l'appellent. Ce socle ne porte que la résolution et la traduction des refus.
      class BaseController < Api::V1::BaseController
        # ISC-225 — tout ce domaine vit sur la spine Recording, hub-scopée.
        before_action -> { require_scope!(:projecto) }

        private

        # Le pendant API de `visible_recording!` (ApplicationController) :
        #
        #   · résolu dans `openable_recordings` — #1170 : on RÉSOUT large (un
        #     projet du hub qu'on ne fait que lire), et c'est la garde du modèle
        #     (`ProjectWriteGuarded`) qui refuse l'écriture en 403
        #     `read_only_project`, jamais un 404 qui mentirait ;
        #   · borné au(x) TYPE(S) attendu(s) (#479) : un id d'un autre outil est
        #     un 404, pas un geste plausible mais faux ;
        #   · un outil éteint par le hub (#1025) n'a plus de porte, ici non plus.
        def recording_of!(types, id)
          recording = openable_recordings.where(recordable_type: Array(types).map(&:to_s)).find(id)
          eteints = Tool.disabled_kinds_for(Current.hub)
          raise ActiveRecord::RecordNotFound if eteints.any? && eteints.include?(recording.tool_kind)

          recording
        end

        # Les ANNEXES d'un recording qui n'incluent pas `ProjectWriteGuarded`
        # (catégories, opt-outs, liens publics…) n'ont pas de garde au modèle :
        # l'écriture se demande ici, avec le même refus (403 `read_only_project`).
        def exiger_ecriture!(projet)
          raise Project::ReadOnlyAccess, projet unless projet&.writable_by?(Current.user)
        end

        def render_recording(recording, status: :ok)
          render json: RecordingResource.new(recording).serialize, status: status
        end

        # Les listes ordonnées arrivent comme à l'écran : `order: [{ id:, position: }]`.
        def order_entries
          Array(params[:order]).map { |e| e.respond_to?(:permit) ? e.permit(:id, :position).to_h : e.to_h }
        end

        def bool(value) = ActiveModel::Type::Boolean.new.cast(value) || false

        # Un sous-ensemble de clés de premier niveau, SEULEMENT celles présentes :
        # les gestes de l'écran raisonnent « par clé présente » (#252) — une clé
        # absente ne bouge rien, une clé présente et vide efface.
        def present_keys(*keys)
          keys.each_with_object({}) do |key, acc|
            next unless params.key?(key)

            value = params[key]
            acc[key] = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value
          end
        end
      end
    end
  end
end
