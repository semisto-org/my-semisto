module Planto
  # ISC-221 — suggestions du catalogue botanique pour le champ « nom latin » d'une
  # palette. Le catalogue est GLOBAL et en lecture ouverte (`READ_OPEN_SHELLS`) :
  # la seule garde est d'être connecté. Pas de grant `conceptio` exigé — un membre
  # qui compose une palette n'a pas à être designer.
  class VarietySuggestionsController < ApplicationController
    LIMIT = 12

    def index
      query = params[:q].to_s.strip
      varieties = query.length < 2 ? Plant::Variety.none : Plant::Variety.matching(query).alphabetical.limit(LIMIT)

      render json: varieties.map { |v|
        { id: v.id, latin_name: v.latin_name, common_names_fr: v.common_names_fr.presence }
      }
    end
  end
end
