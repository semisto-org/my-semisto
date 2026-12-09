module HubSettings
  # ISC-918 (#1045) — L'INTERRUPTEUR. C'est LUI la fonctionnalité demandée, pas
  # la page qu'il allume : Michael a assumé l'exposition d'un écran public à la
  # condition expresse de pouvoir l'éteindre et le rallumer à volonté.
  #
  # Admins du hub seulement (garde portée par `HubSettings::BaseController`), et
  # l'écran dit COMBIEN DE PERSONNES ATTENDENT ENCORE : c'est ce chiffre qui
  # indique quand refermer la fenêtre — il tombe à zéro tout seul au fil de la
  # présentation.
  class WelcomeScreenController < BaseController
    def show
      return redirige_vers_react
      @enabled = WelcomeScreen.enabled?(current_hub)
      @people = WelcomeScreen.pending(current_hub).to_a
    end

    def update
      etat = WelcomeScreen.store!(current_hub, params[:enabled])
      redirect_to hub_settings_welcome_screen_path,
                  notice: t(etat ? "welcome.settings.turned_on" : "welcome.settings.turned_off")
    end
  end
end
