module Api
  module V1
    # v2 « My Bar » (`MyBar`): the summary of the bottom bar, its event pill
    # and the days of its Agenda panel. Reads only what « Mes tâches », « Mon
    # agenda » and « Mes heures » already give the same person. The portal
    # session (member only) is refused, like every team surface.
    class MyBarController < BaseController
      def show
        render json: { my_bar: MyBar.new(Current.user, Current.hub, projecto: @current_api_token.scope?(:projecto, Current.hub)).as_json }
      end
    end
  end
end
