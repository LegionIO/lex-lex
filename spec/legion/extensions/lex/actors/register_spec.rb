# frozen_string_literal: true

require 'legion/extensions/lex/actors/register'

RSpec.describe Legion::Extensions::Lex::Actor::Register do
  it 'consumes catalog registrations without creating a task or requiring a parent' do
    actor = described_class.allocate
    expect(actor).to be_a(Legion::Extensions::Actors::Subscription)
    expect(actor.function).to eq('save')
    expect(actor.generate_task?).to be(false)
    expect(actor.check_subtask?).to be(false)
  end
end
