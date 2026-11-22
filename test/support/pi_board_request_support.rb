# frozen_string_literal: true

# A request to another controller of the board from a controller test
# (IAEDP-163: each resource of the board has its own controller), for tests that
# change the board through one and look at it through ProgramBoardsController.
module PiBoardRequestSupport
  def request_to(controller, verb, action, **)
    saved = @controller
    @controller = controller.new
    public_send(verb, action, **)
  ensure
    @controller = saved
  end
end
