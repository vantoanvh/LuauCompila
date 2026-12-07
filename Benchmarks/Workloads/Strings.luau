--!optimize 2
--!strict

--[[
	String workloads: concatenation, interpolation, formatting, byte and substring access, pattern matching, conversion, buffers, and utf8.
]]

const Workloads = {
	{
		Name = "strings/concat-operator",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Text = "item" .. Index .. ":" .. Index * 2 .. "/" .. "end"
					Total += #Text
					local Pair = Text .. Text
					Total += #Pair
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/concat-accumulate",
		Iterations = 8000,
		Source = [=[
			return function(N)
				local Text = ""
				for Index = 1, N do
					Text ..= "x"
					Text = Text .. Index % 10
				end
				return #Text + string.byte(Text, #Text)
			end
		]=],
	},
	{
		Name = "strings/interpolation",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Total = 0
				local Name = "player"
				for Index = 1, N do
					local Text = `{Name}{Index}: score={Index * 3} ratio={Index / 4}`
					Total += #Text
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/format",
		Iterations = 20000,
		Source = [=[
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Text = string.format("%d|%s|%5.2f|%x|%05d|%q", Index, "name", Index / 7, Index, Index, "q")
					Total += #Text
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/byte-scan",
		Iterations = 200,
		Source = [=[
			local Text = string.rep("The quick brown fox jumps over the lazy dog. ", 4)
			return function(N)
				local Sum = 0
				for Round = 1, N do
					for Index = 1, #Text do
						Sum += string.byte(Text, Index)
					end
				end
				return Sum
			end
		]=],
	},
	{
		Name = "strings/sub-scan",
		Iterations = 200,
		Source = [=[
			local Text = string.rep("abcdefghij", 18)
			return function(N)
				local Count = 0
				for Round = 1, N do
					for Index = 1, #Text do
						if string.sub(Text, Index, Index) == "e" then
							Count += 1
						end
					end
					Count += #string.sub(Text, Round % 10 + 1, -3)
				end
				return Count
			end
		]=],
	},
	{
		Name = "strings/char-build",
		Iterations = 24000,
		Source = [=[
			return function(N)
				local Parts = {}
				for Index = 1, N do
					Parts[Index] = string.char(65 + Index % 26, 97 + Index % 26)
				end
				local Text = table.concat(Parts)
				return #Text + string.byte(Text, N)
			end
		]=],
	},
	{
		Name = "strings/find-plain",
		Iterations = 20000,
		Source = [=[
			local Haystack = string.rep("lorem ipsum dolor sit amet ", 8) .. "needle here"
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Start, Stop = string.find(Haystack, "needle", 1, true)
					Total += Start + Stop + (string.find(Haystack, "zzz", 1, true) or 0) + Index % 3
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/find-pattern",
		Iterations = 12000,
		Source = [=[
			local Text = "alpha=1, beta=22, gamma=333, delta=4444"
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Start, Stop = string.find(Text, "%a+=%d%d%d%d")
					Total += Start + Stop
					Total += string.find(Text, "gamma", 1, true) + (string.find(Text, "^alpha") or 0)
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/match-captures",
		Iterations = 7500,
		Source = [=[
			local Line = "2024-03-15 ERROR [net] connection lost: code=503"
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Year, Month, Day = string.match(Line, "(%d+)-(%d+)-(%d+)")
					local Level, Tag = string.match(Line, "(%u+) %[(%w+)%]")
					local Code = tonumber(string.match(Line, "code=(%d+)"))
					Total += tonumber(Year) + tonumber(Month) + tonumber(Day) + #Level + #Tag + Code
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/gmatch-words",
		Iterations = 900,
		Source = [=[
			local Text = string.rep("the quick brown fox jumps over the lazy dog ", 6)
			return function(N)
				local Total = 0
				for Round = 1, N do
					for Word in string.gmatch(Text, "%a+") do
						Total += #Word
					end
					for Key, Value in string.gmatch("a=1,b=2,c=3", "(%w+)=(%w+)") do
						Total += #Key + tonumber(Value)
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/gsub",
		Iterations = 1600,
		Source = [=[
			local Text = "hello world, hello luau, hello benchmark"
			local Map = { hello = "bye", world = "all" }
			return function(N)
				local Total = 0
				for Index = 1, N do
					local A, CountA = string.gsub(Text, "hello", "hi")
					local B = string.gsub(Text, "%w+", Map)
					local C = string.gsub(Text, "%a+", function(Word)
						return string.upper(string.sub(Word, 1, 1)) .. string.sub(Word, 2)
					end)
					local D = string.gsub(Text, "(%w+) (%w+)", "%2 %1")
					Total += #A + CountA + #B + #C + #D
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/rep-reverse-case",
		Iterations = 12000,
		Source = [=[
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Text = string.rep("ab", Index % 8 + 1, "-")
					local Upper = string.upper(Text)
					local Lower = string.lower(Upper)
					Total += #Text + #string.reverse(Lower) + string.byte(Upper, 1)
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/length-and-equality",
		Iterations = 18000,
		Source = [=[
			local Words = { "alpha", "beta", "gamma", "delta", "alpha" }
			local Keys = { "alpha", "beta", "gamma", "delta" }
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Word = Words[Index % 5 + 1]
					Total += #Word
					if Word == Keys[Index % 4 + 1] then
						Total += 1
					end
					if Word ~= "gamma" and #Word > 4 then
						Total += 2
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/tostring-tonumber",
		Iterations = 7500,
		Source = [=[
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Text = tostring(Index)
					local Back = tonumber(Text)
					local Float = tostring(Index / 8)
					Total += #Text + Back + #Float + tonumber("0x" .. "ff") + (tonumber("zz", 36) % 7) + (tonumber("abc") or 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/split-join",
		Iterations = 2400,
		Source = [=[
			local Line = "id,name,score,level,rank,team,region,status"
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Fields = {}
					local Position = 1
					while true do
						local Comma = string.find(Line, ",", Position, true)
						if not Comma then
							Fields[#Fields + 1] = string.sub(Line, Position)
							break
						end
						Fields[#Fields + 1] = string.sub(Line, Position, Comma - 1)
						Position = Comma + 1
					end
					Total += #Fields + #table.concat(Fields, ";")
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/method-syntax",
		Iterations = 10000,
		Source = [=[
			local Text = "Method Call Syntax"
			return function(N)
				local Total = 0
				for Index = 1, N do
					Total += Text:byte(Index % 18 + 1) + #Text:lower() + (Text:find("Call", 1, true)) + #Text:sub(3, 8) + #Text:rep(2)
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/buffer-readwrite",
		Iterations = 150,
		Source = [=[
			return function(N)
				local Data = buffer.create(1024)
				for Round = 1, N do
					for Offset = 0, 1020, 4 do
						buffer.writeu32(Data, Offset, Offset + Round)
					end
					buffer.writef64(Data, 8, Round / 3)
					buffer.writeu8(Data, 3, Round % 256)
				end
				local Sum = 0
				for Offset = 0, 1020, 4 do
					Sum += buffer.readu32(Data, Offset) % 1000
				end
				return Sum + buffer.readf64(Data, 8) + buffer.readu8(Data, 3) + buffer.len(Data)
			end
		]=],
	},
	{
		Name = "strings/buffer-string-conversion",
		Iterations = 7000,
		Source = [=[
			local Text = "buffer string conversion benchmark text"
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Data = buffer.fromstring(Text)
					buffer.writeu8(Data, 0, 66 + Index % 10)
					Total += #buffer.tostring(Data) + buffer.readu8(Data, 0) + #buffer.readstring(Data, 2, 6)
					buffer.writestring(Data, 0, "XY")
					Total += buffer.readi16(Data, 0) % 100
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/utf8-operations",
		Iterations = 1600,
		Source = [=[
			local Text = utf8.char(104, 233, 108, 108, 111, 32, 119, 246, 114, 108, 100, 32, 10003, 32, 26085, 26412, 35486)
			return function(N)
				local Total = 0
				for Round = 1, N do
					Total += utf8.len(Text)
					for Position, Code in utf8.codes(Text) do
						Total += Code % 13 + Position
					end
					for Index = 1, 6 do
						Total += #utf8.char(224 + Index, 8364) + utf8.codepoint(Text, utf8.offset(Text, Index))
					end
					Total += utf8.offset(Text, 5)
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/pack-unpack",
		Iterations = 18000,
		Source = [=[
			return function(N)
				local Total = 0
				for Index = 1, N do
					local Packed = string.pack("<I4 d s1", Index, Index / 3, "tag")
					local A, B, C = string.unpack("<I4 d s1", Packed)
					Total += #Packed + A + #C + B
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/caesar-cipher",
		Iterations = 60,
		Source = [=[
			local Message = string.rep("Attack at dawn, defend at dusk! ", 4)
			local function Shift(Text, Amount)
				local Out = table.create(#Text)
				for Index = 1, #Text do
					local Code = string.byte(Text, Index)
					if Code >= 65 and Code <= 90 then
						Code = (Code - 65 + Amount) % 26 + 65
					elseif Code >= 97 and Code <= 122 then
						Code = (Code - 97 + Amount) % 26 + 97
					end
					Out[Index] = string.char(Code)
				end
				return table.concat(Out)
			end
			return function(N)
				local Total = 0
				for Round = 1, N do
					local Encoded = Shift(Message, Round % 25 + 1)
					local Decoded = Shift(Encoded, 26 - (Round % 25 + 1))
					if Decoded == Message then
						Total += #Encoded
					end
				end
				return Total
			end
		]=],
	},
	{
		Name = "strings/intern-heavy-keys",
		Iterations = 30000,
		Source = [=[
			return function(N)
				local Registry = {}
				local Total = 0
				for Index = 1, N do
					local Key = "k" .. Index % 97
					Registry[Key] = (Registry[Key] or 0) + 1
					Total += Registry[Key]
				end
				return Total
			end
		]=],
	},
}

return Workloads
