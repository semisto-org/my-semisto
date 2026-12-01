module Api
  module V1
    module Financio
      # Parité interface ↔ API (2026-10-05) — surface API de la lentille Finances.
      # Même garde que les écrans (`Financio::BaseController`, ISC-1509) : le droit
      # `financio` du hub courant, ici porté par le scope du jeton et recoupé au
      # grant de son porteur à chaque requête (ISC-372/373). Hub-scopé par
      # `set_api_hub`, hérité.
      class BaseController < Api::V1::BaseController
        before_action -> { require_scope!(:financio) }
      end
    end
  end
end
