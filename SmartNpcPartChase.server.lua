local PathfindingService = game:GetService("PathfindingService")

-- Put this Script inside the NPC model.
-- Target setup:
--   1. Preferred: add an ObjectValue named "TargetPart" under this Script and set it to the part to chase.
--   2. Fallback: create a BasePart named "ChaseTarget" in Workspace.
local TARGET_OBJECT_VALUE_NAME = "TargetPart"
local TARGET_PART_NAME = "ChaseTarget"

local CHASE_UPDATE_INTERVAL = 0.05
local REPATH_INTERVAL = 0.35
local TARGET_REPATH_DISTANCE = 5
local DIRECT_CHASE_DISTANCE = 55
local WAYPOINT_REACHED_DISTANCE = 3
local PREDICTION_TIME = 0.25
local STUCK_CHECK_INTERVAL = 0.75
local STUCK_DISTANCE = 1.25
local GROUND_WAIT = 0.03

local character = script.Parent
local humanoid = character:WaitForChild("Humanoid")
local rootPart = character:WaitForChild("HumanoidRootPart")

local path = PathfindingService:CreatePath({
	AgentCanJump = true,
	AgentCanClimb = true,
	WaypointSpacing = 4,
	Costs = {
		Water = 20,
	},
})

local waypoints = {}
local waypointIndex = 1
local blockedConnection
local lastPathTargetPosition
local lastRepathTime = 0
local forceRepath = true
local lastStuckCheckTime = 0
local lastStuckCheckPosition = rootPart.Position

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.FilterDescendantsInstances = { character }

local function disconnectBlockedConnection()
	if blockedConnection then
		blockedConnection:Disconnect()
		blockedConnection = nil
	end
end

local function getTargetPart()
	local targetObjectValue = script:FindFirstChild(TARGET_OBJECT_VALUE_NAME)
	if targetObjectValue and targetObjectValue:IsA("ObjectValue") then
		local target = targetObjectValue.Value
		if target and target:IsA("BasePart") then
			return target
		end
	end

	local target = workspace:FindFirstChild(TARGET_PART_NAME)
	if target and target:IsA("BasePart") then
		return target
	end

	return nil
end

local function waitForGround()
	while humanoid.FloorMaterial == Enum.Material.Air and humanoid.Health > 0 do
		task.wait(GROUND_WAIT)
	end
end

local function getPredictedTargetPosition(targetPart)
	return targetPart.Position + targetPart.AssemblyLinearVelocity * PREDICTION_TIME
end

local function hasLineOfSight(targetPart)
	local origin = rootPart.Position
	local targetPosition = targetPart.Position
	local result = workspace:Raycast(origin, targetPosition - origin, raycastParams)

	return not result or result.Instance == targetPart or result.Instance:IsDescendantOf(targetPart)
end

local function shouldRepath(targetPosition)
	if os.clock() - lastRepathTime < REPATH_INTERVAL then
		return false
	end

	if forceRepath or not lastPathTargetPosition then
		return true
	end

	return (targetPosition - lastPathTargetPosition).Magnitude >= TARGET_REPATH_DISTANCE
end

local function resetPath()
	disconnectBlockedConnection()
	waypoints = {}
	waypointIndex = 1
	forceRepath = true
end

local function computePath(targetPosition)
	waitForGround()

	local success, errorMessage = pcall(function()
		path:ComputeAsync(rootPart.Position, targetPosition)
	end)

	lastRepathTime = os.clock()
	forceRepath = false

	if not success or path.Status ~= Enum.PathStatus.Success then
		warn("NPC path not computed:", errorMessage or path.Status.Name)
		resetPath()
		return false
	end

	disconnectBlockedConnection()
	waypoints = path:GetWaypoints()
	waypointIndex = 2
	lastPathTargetPosition = targetPosition

	blockedConnection = path.Blocked:Connect(function(blockedWaypointIndex)
		if blockedWaypointIndex >= waypointIndex then
			forceRepath = true
		end
	end)

	return #waypoints >= waypointIndex
end

local function advancePastReachedWaypoints()
	while waypoints[waypointIndex] do
		local waypointPosition = waypoints[waypointIndex].Position
		if (rootPart.Position - waypointPosition).Magnitude > WAYPOINT_REACHED_DISTANCE then
			break
		end

		waypointIndex += 1
	end
end

local function followCurrentWaypoint()
	advancePastReachedWaypoints()

	local waypoint = waypoints[waypointIndex]
	if not waypoint then
		forceRepath = true
		return
	end

	if waypoint.Action == Enum.PathWaypointAction.Jump then
		humanoid.Jump = true
	end

	humanoid:MoveTo(waypoint.Position)
end

local function chaseDirectly(targetPosition)
	resetPath()
	humanoid:MoveTo(targetPosition)
end

local function updateStuckState()
	local now = os.clock()
	if now - lastStuckCheckTime < STUCK_CHECK_INTERVAL then
		return
	end

	local movedDistance = (rootPart.Position - lastStuckCheckPosition).Magnitude
	if movedDistance < STUCK_DISTANCE and humanoid.MoveDirection.Magnitude > 0 then
		forceRepath = true
		humanoid.Jump = true
	end

	lastStuckCheckTime = now
	lastStuckCheckPosition = rootPart.Position
end

local function chaseTarget(targetPart)
	local targetPosition = getPredictedTargetPosition(targetPart)
	local distanceToTarget = (targetPosition - rootPart.Position).Magnitude

	if distanceToTarget <= DIRECT_CHASE_DISTANCE and hasLineOfSight(targetPart) then
		chaseDirectly(targetPosition)
		return
	end

	if shouldRepath(targetPosition) then
		computePath(targetPosition)
	end

	followCurrentWaypoint()
end

while humanoid.Health > 0 do
	local targetPart = getTargetPart()
	if not targetPart then
		resetPath()
		humanoid:MoveTo(rootPart.Position)
	else
		updateStuckState()
		chaseTarget(targetPart)
	end

	task.wait(CHASE_UPDATE_INTERVAL)
end

disconnectBlockedConnection()
