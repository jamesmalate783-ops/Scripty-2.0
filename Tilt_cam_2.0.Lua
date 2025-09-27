-- Safe LocalScript: StarterPlayer > StarterPlayerScripts
-- Includes toggle UI (black/red) + non-compounding orbit + smooth drop-shake

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local rng = Random.new()

-- If UI already exists (script re-ran), remove it to avoid duplicates
local existing = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("CameraEffectsUI")
if existing then existing:Destroy() end

-- UI Toggle Button (black + red)
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CameraEffectsUI"
screenGui.ResetOnSpawn = false
screenGui.Parent = player:WaitForChild("PlayerGui")
screenGui.IgnoreGuiInset = true

local toggleButton = Instance.new("TextButton")
toggleButton.Size = UDim2.new(0, 140, 0, 44)
toggleButton.Position = UDim2.new(0.5, -70, 1, -80)
toggleButton.AnchorPoint = Vector2.new(0.5, 1)
toggleButton.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
toggleButton.TextColor3 = Color3.fromRGB(255, 60, 60)
toggleButton.Font = Enum.Font.GothamBold
toggleButton.TextSize = 18
toggleButton.Text = "Camera: ON"
toggleButton.Parent = screenGui
toggleButton.AutoButtonColor = false

local corner = Instance.new("UICorner", toggleButton)
corner.CornerRadius = UDim.new(0, 10)
local stroke = Instance.new("UIStroke", toggleButton)
stroke.Color = Color3.fromRGB(255, 60, 60)
stroke.Thickness = 2

-- ===== SETTINGS =====
local enabled = true

-- tilt / orbit
local tiltAmount = 7
local tiltSpeed = 3.5
local currentTilt = 0
local lastCamCFrame = nil

-- bobbing
local bobSpeed = 7
local bobAmount = 0.035
local currentBob = 0

-- impact
local lastYVel = 0
local impactOffset = 0
local impactDecay = 5.5
local impactStrength = 0.25

-- breathing
local breathTime = 0
local breathSpeed = 1.4
local breathAmount = 0.03

-- orbit smoothing (offset we apply relative to base)
local orbitCFrame = CFrame.new()
local orbitSmoothing = 0.12

-- smooth scroll zoom (and speed-based FOV)
local targetFOV = camera.FieldOfView or 70
local currentFOV = targetFOV
local zoomStep = 5
local minFOV, maxFOV = 40, 90
local zoomSpeed = 8
local speedFOVBoost = 15
local maxSpeed = 40

-- camera shake
local shakeIntensity = 0
local shakeDecay = 5

-- Reset offsets (used when toggling off)
local function resetOffsetsToCamera()
	local ok, inv = pcall(function() return orbitCFrame:Inverse() end)
	if ok then
		local base = camera.CFrame * inv
		camera.CFrame = base
	end
	orbitCFrame = CFrame.new()
	currentTilt = 0
	currentBob = 0
	impactOffset = 0
	shakeIntensity = 0
	breathTime = 0
	currentFOV = camera.FieldOfView
	targetFOV = currentFOV
end

local function toggleCamera()
	enabled = not enabled
	if enabled then
		toggleButton.Text = "Camera: ON"
		TweenService:Create(toggleButton, TweenInfo.new(0.18), {
			BackgroundColor3 = Color3.fromRGB(20,20,20),
			TextColor3 = Color3.fromRGB(255,60,60),
		}):Play()
		targetFOV = camera.FieldOfView
		currentFOV = targetFOV
	else
		toggleButton.Text = "Camera: OFF"
		TweenService:Create(toggleButton, TweenInfo.new(0.18), {
			BackgroundColor3 = Color3.fromRGB(60,0,0),
			TextColor3 = Color3.fromRGB(200,200,200),
		}):Play()
		-- immediately clear offsets
		resetOffsetsToCamera()
	end
end

toggleButton.MouseButton1Click:Connect(toggleCamera)

-- Scroll zoom handler
UIS.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		targetFOV = math.clamp(targetFOV - input.Position.Z * zoomStep, minFOV, maxFOV)
	end
end)

-- Main loop
RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	if not character then return end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not hrp or not humanoid then return end

	-- If disabled, keep script alive but don't apply effects
	if not enabled then return end

	local speed = hrp.Velocity.Magnitude

	-- TILT (yaw + subtle strafe)
	local targetTilt = 0
	if lastCamCFrame then
		local delta = camera.CFrame:ToObjectSpace(lastCamCFrame)
		local _, y, _ = delta:ToEulerAnglesXYZ()
		targetTilt = math.clamp(y * (tiltAmount * 12), -tiltAmount, tiltAmount)
	end
	lastCamCFrame = camera.CFrame

	local moveDir = hrp.CFrame:VectorToObjectSpace(hrp.Velocity)
	local sideVel = moveDir.X
	targetTilt = targetTilt + math.clamp(sideVel / 12, -1, 1) * tiltAmount * 0.5
	currentTilt = currentTilt + (targetTilt - currentTilt) * math.clamp(tiltSpeed * dt, 0, 1)

	-- BOBBING
	local offsetY = 0
	if speed > 2 then
		currentBob = currentBob + dt * bobSpeed * (speed / 16)
		offsetY = math.sin(currentBob) * bobAmount * (speed / 16)
	else
		currentBob = 0
	end

	-- IMPACT / landing
	local yVel = hrp.Velocity.Y
	if lastYVel < -30 and math.abs(yVel) < 1 then
		impactOffset = -impactStrength
		shakeIntensity = math.max(shakeIntensity, 0.35) -- trigger shake on heavy landing
	end
	lastYVel = yVel
	impactOffset = impactOffset + (0 - impactOffset) * math.clamp(impactDecay * dt, 0, 1)

	-- BREATHING
	breathTime = breathTime + dt * breathSpeed
	local breathOffset = math.sin(breathTime) * breathAmount

	-- desired orbit offset (roll + vertical)
	local desiredOrbit = CFrame.Angles(0, 0, math.rad(-currentTilt))
		* CFrame.new(0, offsetY + impactOffset + breathOffset, 0)

	-- compute base (camera without our previous orbit) safely
	local ok, inv = pcall(function() return orbitCFrame:Inverse() end)
	local base = camera.CFrame
	if ok then
		base = camera.CFrame * inv
	end

	-- smoothly update orbitCFrame
	orbitCFrame = orbitCFrame:Lerp(desiredOrbit, math.clamp(orbitSmoothing, 0, 1))

	-- apply transient shake on top (do not bake into orbitCFrame permanently)
	local appliedOrbit = orbitCFrame
	if shakeIntensity > 0.001 then
		local shakeAngleMax = 2.5 -- degrees
		local sx = rng:NextNumber(-1, 1) * shakeAngleMax * shakeIntensity
		local sy = rng:NextNumber(-1, 1) * shakeAngleMax * shakeIntensity
		local shakeCf = CFrame.Angles(math.rad(sx), math.rad(sy), 0)
		-- also add a subtle positional shake for that drop feel
		local px = rng:NextNumber(-1,1) * 0.02 * shakeIntensity
		local py = rng:NextNumber(-1,1) * 0.02 * shakeIntensity
		appliedOrbit = appliedOrbit * shakeCf * CFrame.new(px, py, 0)
		shakeIntensity = math.max(0, shakeIntensity - shakeDecay * dt)
	end

	-- apply without compounding: base * appliedOrbit
	camera.CFrame = base * appliedOrbit

	-- FOV (scroll + speed)
	local speedScale = math.clamp(speed / maxSpeed, 0, 1)
	local extraFOV = speedScale * speedFOVBoost
	local finalTargetFOV = math.clamp(targetFOV + extraFOV, minFOV, maxFOV)
	currentFOV = currentFOV + (finalTargetFOV - currentFOV) * math.clamp(zoomSpeed * dt, 0, 1)
	camera.FieldOfView = currentFOV
end)
