
local props = {}
local changes = {}

local function perform(name, valueType, updateFunction)
    local valueObj = script:FindFirstChild(name)

    if valueObj then
        props[name] = valueObj.Value
    else
        return
    end

    if updateFunction then
        changes[name] = valueObj.Changed:Connect(function(newValue)
            props[name] = newValue
            updateFunction()
        end)
    end
end

local function performAll()
    perform("InitialElevation", "NumberValue", nil)
    perform("InitialDistance", "NumberValue", nil)

    print("done");
end
