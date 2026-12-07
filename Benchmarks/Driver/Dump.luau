--!optimize 2
--!strict

--[[
	Prints every workload for the runner, which cannot read Luau tables: ours, then the ones fetched with Ouro.
	Fields are separated by byte 1 and records end with byte 2.
]]

const Workloads = require("../Workloads")

type OuroWorkload = { name: string, src: string }

const function Dump(OuroWorkloads: { OuroWorkload })
	for _, Workload in Workloads do
		print(`{Workload.Name}\1{Workload.Iterations}\1{Workload.Source}\2`)
	end

	--// these take no iteration count
	for _, Workload in OuroWorkloads do
		print(`ouro/{Workload.name}\1{0}\1{Workload.src}\2`)
	end
end

return Dump
