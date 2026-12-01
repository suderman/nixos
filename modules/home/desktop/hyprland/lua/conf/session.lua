local M = {}

function M.apply(host)
	hl.monitor({
		output = "",
		mode = "preferred",
		position = "0x0",
		scale = "1",
	})

	for _, monitor in ipairs(host.monitors or {}) do
		hl.monitor(monitor)
	end

	hl.config({
		render = {
			-- Prevent fullscreen SDR apps (mpv, Chromium) from auto-modesetting HDR-capable monitors into HDR.
			cm_auto_hdr = 0,
		},
		xwayland = {
			force_zero_scaling = true,
		},
	})

	for key, value in pairs(host.env or {}) do
		hl.env(key, value)
	end

	hl.on("hyprland.start", function()
		for _, command in ipairs(host.exec_once or {}) do
			hl.dispatch(hl.dsp.exec_cmd(command))
		end
	end)
end

return M
