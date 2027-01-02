module Api
  module V1
    # Academy › Idées in React (`/app/academy/ideas`), in the current hub: the page
    # (what is in progress, what waits in the reserve, what became an activity), the
    # card of one idea with its seven questions, and the sorting of the notebook.
    # The guard is the scope `academio` of `Api::V1::Academio::BaseController`, read
    # again at each request; the writes go through `/academio/ideas`. An idea of
    # another hub does not exist: 404.
    class MyAcademyIdeasController < Academio::BaseController
      # `q` searches titles, notes, category and tags; `theme` keeps one theme. Both
      # only narrow the reserve.
      def index
        notes = Current.hub.idea_notes.kept.includes(:owner, :training_type, :training_location, interest_test: :answers)
                       .with_rich_text_notes.with_rich_text_audience.with_rich_text_takeaways.order(updated_at: :desc).to_a
        q = params[:q].to_s.strip
        theme = IdeaNote::THEMES.find { |t| t == params[:theme] }
        found = q.present? ? Current.hub.idea_notes.search_query(q).pluck(:id).to_set : nil

        render json: AcademyIdeasResource.new(
          AcademyIdeasResource::Page.new(ideas: notes, found: found, q: q, theme: theme, sessions: sessions_of(notes),
                                         set_aside: Current.hub.idea_notes.where(stage: "set_aside").count)
        ).serialize
      end

      def show
        idea = Current.hub.idea_notes.find(params[:id])
        render json: AcademyIdeaResource.new(AcademyIdeaResource::Page.new(idea: idea, sessions: sessions_of([ idea ]).fetch(idea.id, []))).serialize
      end

      # Its interest test, and what the answers say.
      def interest
        render json: AcademyIdeaInterestResource.new(Current.hub.idea_notes.find(params[:id])).serialize
      end

      def sorting
        ideas = Current.hub.idea_notes.includes(:training_type).with_rich_text_notes.with_rich_text_audience.with_rich_text_takeaways.order(:title).to_a
        render json: AcademyIdeasSortingResource.new(AcademyIdeasSortingResource::Page.new(ideas: ideas)).serialize
      end

      private

      # Only the sessions this person can open: a session is closed to who is not in it.
      def sessions_of(ideas)
        accessible_projects.where(idea_note_id: ideas.map(&:id)).where.not(status: "trashed").order(:starts_on, :id).group_by(&:idea_note_id)
      end
    end
  end
end
