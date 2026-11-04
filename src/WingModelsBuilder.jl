module WingModelsBuilder

using WGLMakie
using Bonito
using WingModels
using DelimitedFiles: readdlm

export app, main

set_theme!(theme_latexfonts(); fontsize = 14)

const AEROFOIL_OPTIONS = Dict(
    "NACA 4 series" => (:naca, NACA4),
    "Flat plate" => (:plate, RectangularAerofoil),
    "Seagull" => (:seagull, LiuAerofoil),
    "Merganser" => (:merganser, LiuAerofoil),
    "Teal" => (:teal, LiuAerofoil),
    "Empirical" => (:empirical, EmpiricalAerofoil),
)

const AVIAN_AEROFOIL_PARAMETERS = Dict(
    :seagull => [3.8735, -0.807, 0.771, -15.246, 26.482, -18.975, 4.6232, 0.14, 1.333, 0.1, 3.546],
    :merganser => [3.9385, 0.7466, 1.84, -23.1743, 58.3057, -64.3674, 25.7629, 0.14, 1.333, 0.05, 4.0],
    :teal => [3.9917, -0.3677, 0.0239, 1.7804, -13.6875, 18.276, -8.279, 0.11, 4.0, 0.05, 4.0],
)

const PLANFORM_OPTIONS = Dict(
    "Rectangular" => (:rect, RectangularPlanform),
    "Trapezoidal" => (:trap, TrapezoidalPlanform),
    "Elliptical" => (:elliptical, EllipticalPlanform),
    "Seagull" => (:seagull, EmpiricalPlanform),
    "Merganser" => (:merganser, EmpiricalPlanform),
    "Teal" => (:teal, EmpiricalPlanform),
    "Empirical" => (:empirical, EmpiricalPlanform),
    "Seagull_2p" => (:seagull2p, LiuPlanform),
    "Merganser_2p" => (:merganser2p, LiuPlanform),
    "Teal_2p" => (:teal2p, LiuPlanform),
)

const AVIAN_PLANFORM_PARAMETERS = Dict(
    :seagull2p => [0.423, 0.485, 26.08, -209.92, 637.21, -945.068, 695.03, 0.388],
    :merganser2p => [0.383, 0.465, 39.1, -323.8, 978.7, -1417.0, 1001.0, 0.423],
    :teal2p => [0.536, 0.808, -66.1, 435.6, -1203.0, 1664.1, -1130.2, 0.545],
    :seagull => ["data/seagull.csv", 1.0],
    :merganser => ["data/merganser.csv", 1.0],
    :teal => ["data/teal.csv", 1.0],
)

function build_model(T, params)
    any(isnothing, params) && return nothing
    if T <: Union{EmpiricalAerofoil, EmpiricalPlanform}
        file, λ = params[1], params[2]
        isfile(file) || return nothing
        return T(readdlm(file, ','), λ)
    end
    return T(params...)
end

function empirical_points(obj::Union{EmpiricalAerofoil, EmpiricalPlanform})
    x = @view obj.data[:, 1]
    y1 = @view obj.data[:, 2]
    y2 = @view obj.data[:, 3]
    return vcat(Point2f.(x, y1), Point2f.(x, y2))
end
empirical_points(::Any) = Point2f[]

function create_controls!(obj, name, options, presets)
    key, T = options[name]

    if haskey(presets, key)
        obj[] = build_model(T, presets[key])
        return DOM.div()
    end

    obj[] = nothing

    if key == :empirical
        tb = Bonito.TextField("")
        sl = Bonito.Slider(0.0:0.01:1.0; value = 1.0)
        onany(tb.value, sl.value) do file, λ
            obj[] = build_model(T, (strip(file), λ))
        end
        return Bonito.Col(
            DOM.span("Data file"),
            tb,
            Bonito.Row(DOM.span("λ:"), sl, DOM.span(sl.value)),
        )
    end

    param_names = string.(fieldnames(T))
    fields = [Bonito.TextField("") for _ in param_names]
    onany(getfield.(fields, :value)...) do strs...
        vals = tryparse.(Float64, strs)
        obj[] = build_model(T, vals)
    end

    rows = [Bonito.Grid(DOM.span(p), f; columns = "auto 1fr") for (p, f) in zip(param_names, fields)]
    return Bonito.Col(rows...)
end

function setup_selector(title, options, presets, default_name, obj)
    names = collect(keys(options))
    idx = something(findfirst(==(default_name), names), 1)
    menu = Bonito.Dropdown(names; index = idx)

    controls = map(menu.value) do name
        create_controls!(obj, name, options, presets)
    end

    return Bonito.Card(Bonito.Col(DOM.h4(title), menu, controls))
end

function setup_properties(planform_obj)
    c₀ = @lift isnothing($planform_obj) ? "-" : string(round(chord(0.0, $planform_obj); digits = 4))
    c̄ = @lift isnothing($planform_obj) ? "-" : string(round(mean_chord($planform_obj); digits = 4))
    S = @lift isnothing($planform_obj) ? "-" : string(round(area($planform_obj); digits = 4))

    return Bonito.Card(
        Bonito.Grid(
            DOM.span("Root chord [span⁻¹]:"), DOM.span(c₀),
            DOM.span("Mean chord [span⁻¹]:"), DOM.span(c̄),
            DOM.span("Planform area [span⁻²]:"), DOM.span(S);
            columns = "auto 1fr",
        )
    )
end

function setup_export(aerofoil_obj, planform_obj, spanwise_val)
    btn_wing = Bonito.Button("export")
    btn_aerofoil = Bonito.Button("export aerofoil")
    btn_planform = Bonito.Button("export planform")

    tb_fn = Bonito.TextField("")
    tb_nc = Bonito.TextField("")
    tb_ns = Bonito.TextField("")

    on(btn_wing.value) do _
        fn = strip(tb_fn.value[])
        nchord = tryparse(Int, tb_nc.value[])
        nspan = tryparse(Int, tb_ns.value[])
        ext = splitext(fn)[2]

        if ext ∉ (".stl", ".txt") || isnothing(nchord) || isnothing(nspan)
            @debug "export options not complete"
            return nothing
        end
        if isnothing(aerofoil_obj[]) || isnothing(planform_obj[])
            @debug "nothing to export"
            return nothing
        end

        export_fcn = ext == ".stl" ? write_stl : write_pts
        w = Wing(aerofoil_obj[], planform_obj[])
        export_fcn(fn, w; nchord, nspan)
        @debug "exported wing object with filename" w fn
    end

    on(btn_aerofoil.value) do _
        fn = strip(tb_fn.value[])
        nchord = tryparse(Int, tb_nc.value[])
        if isempty(fn) || isnothing(nchord) || isnothing(aerofoil_obj[])
            @debug "export options not complete or nothing to export"
            return nothing
        end
        write_pts(fn, aerofoil_obj[], spanwise_val[]; n = nchord, delim = ',')
        @debug "exported aerofoil points with filename" aerofoil_obj[] fn
    end

    on(btn_planform.value) do _
        fn = strip(tb_fn.value[])
        nspan = tryparse(Int, tb_ns.value[])
        if isempty(fn) || isnothing(nspan) || isnothing(planform_obj[])
            @debug "export options not complete or nothing to export"
            return nothing
        end
        write_pts(fn, planform_obj[]; n = nspan, delim = ',')
        @debug "exported planform points with filename" planform_obj[] fn
    end

    return Bonito.Card(
        Bonito.Grid(
            btn_wing, btn_aerofoil, btn_planform,
            Bonito.Col(DOM.span("Filename (.stl/.txt)"), tb_fn),
            Bonito.Col(DOM.span("N chord points"), tb_nc),
            Bonito.Col(DOM.span("N span points"), tb_ns);
            columns = "1fr 1fr 1fr",
        )
    )
end

function setup_plots(aerofoil_obj, planform_obj, spanwise_val)
    fig = Figure(size = (520, 600))

    ax_wing = Axis3(fig[1, 1:2]; aspect = :data)
    ax_aerofoil = Axis(
        fig[2, 1];
        title = "aerofoil",
        autolimitaspect = 1,
        xticklabelspace = 10.0,
        yticklabelspace = 10.0,
    )
    ax_planform = Axis(
        fig[2, 2];
        title = "planform",
        autolimitaspect = 1,
        xticklabelspace = 10.0,
        yticklabelspace = 10.0,
        yreversed = true,
    )

    aerofoil_pts = @lift begin
        isnothing($aerofoil_obj) && return Point2{Float64}[]
        WingModels.aerofoil($spanwise_val, $aerofoil_obj; n = 100)
    end
    scatter!(ax_aerofoil, @lift(empirical_points($aerofoil_obj)))
    lines!(ax_aerofoil, aerofoil_pts)

    planform_pts = @lift begin
        isnothing($planform_obj) && return Point2{Float64}[]
        WingModels.planform($planform_obj; n = 100)
    end
    scatter!(ax_planform, @lift(empirical_points($planform_obj)))
    lines!(ax_planform, planform_pts)

    nchord, nspan = 50, 50
    wing_conns = stack(get_conns(2 * nchord, nspan); dims = 1)
    wing_pts = @lift begin
        if isnothing($planform_obj) || isnothing($aerofoil_obj)
            return zeros(Point3f, 2 * nchord * nspan)
        end
        WingModels.wing($aerofoil_obj, $planform_obj; nchord, nspan)
    end
    mesh!(
        ax_wing,
        wing_pts,
        wing_conns;
        visible = @lift(!isnothing($aerofoil_obj) && !isnothing($planform_obj)),
    )

    on(aerofoil_pts) do pts
        !isempty(pts) && autolimits!(ax_aerofoil)
    end
    on(planform_pts) do pts
        !isempty(pts) && autolimits!(ax_planform)
    end
    on(wing_pts) do _
        if !isnothing(aerofoil_obj[]) && !isnothing(planform_obj[])
            autolimits!(ax_wing)
        end
    end

    return fig
end

function app()
    return App() do
        aerofoil_obj = Observable{Any}(nothing)
        planform_obj = Observable{Any}(nothing)
        spanwise_slider = Bonito.Slider(0.0:0.01:1.0; value = 0.0)

        fig = setup_plots(aerofoil_obj, planform_obj, spanwise_slider.value)

        aerofoil_panel = setup_selector(
            "Aerofoil", AEROFOIL_OPTIONS, AVIAN_AEROFOIL_PARAMETERS, "Flat plate", aerofoil_obj
        )
        planform_panel = setup_selector(
            "Planform", PLANFORM_OPTIONS, AVIAN_PLANFORM_PARAMETERS, "Rectangular", planform_obj
        )

        span_control = Bonito.Card(
            Bonito.Row(DOM.span("Span:"), spanwise_slider, DOM.span(spanwise_slider.value))
        )

        left_col = Bonito.Col(Bonito.Card(fig), span_control)

        right_col = Bonito.Col(
            Bonito.Grid(aerofoil_panel, planform_panel; columns = "auto auto"),
            setup_properties(planform_obj),
            setup_export(aerofoil_obj, planform_obj, spanwise_slider.value),
        )

        global_stylesheet = Styles(
            CSS("*", "min-width" => "0 !important", "box-sizing" => "border-box", "background-color" => "#ffffff"),
            CSS("canvas, input, select, button", "max-width" => "100% !important"),
            CSS("canvas", "height" => "auto !important"),
        )

        ui_content = Bonito.Grid(
            left_col, right_col;
            columns = "1fr 1fr",
            rows = "1fr",
            height = "100vh",
            width = "100vw",
        )

        return DOM.div(
            global_stylesheet,
            ui_content,
        )
    end
end

function @main(args)
    host = "127.0.0.1"
    port = 8000
    server = Bonito.Server(app(), host, port)
    println("Serving WingModelsBuilder at http://$host:$port")
    wait(Condition())
    return 0
end

end # module WingModelsBuilder
