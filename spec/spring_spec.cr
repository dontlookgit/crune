require "./spec_helper"

describe Crune::Spring do
  it "reaches its target when advanced without sleeping" do
    spring = Crune::Spring.new(current: 0.0, target: 100.0, stiffness: 170.0, damping: 26.0)
    spring.at_rest?.should be_false

    spring.advance(2.seconds)

    spring.current.should eq(100.0)
    spring.velocity.should eq(0.0)
    spring.at_rest?.should be_true
  end

  it "is deterministic for identical inputs" do
    a = Crune::Spring.new(current: 0.0, target: 50.0)
    b = Crune::Spring.new(current: 0.0, target: 50.0)

    12.times do
      a.advance(1.0 / 60.0)
      b.advance(1.0 / 60.0)
    end

    a.current.should eq(b.current)
    a.velocity.should eq(b.velocity)
  end

  it "retargets while preserving momentum" do
    spring = Crune::Spring.new(current: 0.0, target: 20.0)
    spring.advance(0.08.seconds)
    velocity = spring.velocity

    spring.retarget(100.0)
    spring.velocity.should eq(velocity)
    spring.advance(2.seconds)
    spring.current.should eq(100.0)
  end

  it "rejects invalid tuning" do
    expect_raises(ArgumentError) do
      Crune::Spring.new(stiffness: 0.0)
    end
    expect_raises(ArgumentError) do
      Crune::Spring.new(damping: -1.0)
    end
  end
end

describe Crune::App do
  it "fast-forwards registered springs with advance_time" do
    root = Crune::Box.new(id: "root")
    app = Crune::App.new(root, width: 100, height: 100)
    app.register_spring("fade", initial: 0.0, target: 1.0, stiffness: 170.0, damping: 26.0)

    app.advance_time(2.seconds)

    app.spring_value("fade").should eq(1.0)
    app.spring_at_rest?("fade").should be_true
    app.time.should eq(2.seconds)
  end

  it "lets scripts update a spring target" do
    root = Crune::Box.new(id: "root")
    app = Crune::App.new(root)
    app.register_spring("slide", initial: 0.0)

    app.set_spring_target("slide", 10.0)
    app.advance_time(1.5.seconds)

    app.spring_value("slide").should eq(10.0)
  end

  it "raises for a missing spring" do
    app = Crune::App.new(Crune::Box.new(id: "root"))
    expect_raises(Crune::UnknownSpringError) do
      app.spring("missing")
    end
  end
end
