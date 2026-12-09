# frozen_string_literal: true

require_relative '../test_helper'

# The plugin's cable server is mounted inside Redmine.
class PiBoardCableRouteTest < ActionDispatch::IntegrationTest
  def test_the_cable_server_is_mounted
    route = Rails.application.routes.routes.find { |r| r.path.spec.to_s == '/pi_board/cable' }

    assert route, 'no route for /pi_board/cable'
    assert_equal PiBoardCable.server, route.app.app
  end
end
