-- 科技交易独立逻辑模块

TechTrade = TechTrade or {}

local L = Locale.ConvertTextKey
-- ==========================================
-- 1. 状态表与内部变量
-- ==========================================
-- 交易对象
TechTrade.deal = UI.GetScratchDeal()
-- 科技列表
TechTrade.UsPendingTechs = {}
TechTrade.ThemPendingTechs = {}

-- 虚拟金币账本 (在完成交易后扣除相应的金币)
TechTrade.UsVirtualGold = {}
TechTrade.ThemVirtualGold = {}

-- 交易金币账本
TechTrade.RealGold = {}

TechTrade.isLock = false
TechTrade.isTechIM = false
TechTrade.isAddGold = {}		-- 金币项开关

TechTrade.UsPocketTechIM = nil
TechTrade.ThemPocketTechIM = nil
TechTrade.UsTableTechIM = nil
TechTrade.ThemTableTechIM = nil


-- 控件关联
TechTrade.Controls = {
	UsPocketTech = Controls.UsPocketTechStack,
	ThemPocketTech = Controls.ThemPocketTechStack,
}

-- 列表显示
TechTrade.Labels = {
	UsPocketTech = L"TXT_KEY_DIPLO_TECHS",
	ThemPocketTech = L"TXT_KEY_DIPLO_TECHS",
}

-- 启用提示
TechTrade.TipsEnable = {
	UsPocketTech = L"TXT_KEY_DIPLO_TECH_TRADE_YES",
	ThemPocketTech = L"TXT_KEY_DIPLO_TECH_TRADE_YES_THEM",
}

-- 禁用提示
TechTrade.TipsDisable = {
	UsPocketTech = "[COLOR_WARNING_TEXT]"..L"TXT_KEY_DIPLO_TECH_NEED_DOF_TT_ONE_LINE".."[ENDCOLOR]",
	ThemPocketTech = "[COLOR_WARNING_TEXT]"..L"TXT_KEY_DIPLO_TECH_NEED_DOF_TT_ONE_LINE".."[ENDCOLOR]",
}

TechTrade.isControls = Controls and Controls.UsPocketTechStack and Controls.ThemPocketTechStack and Controls.UsTableTechStack and Controls.ThemTableTechStack

if TechTrade.isControls then
	Controls.UsPocketTech:SetVoid1( 1 )
	Controls.ThemPocketTech:SetVoid1( 1 )
	Controls.UsPocketTechStack:SetHide( true )
	Controls.ThemPocketTechStack:SetHide( true )
	TechTrade.UsPocketTechIM = StackInstanceManager( "PocketTech", "Button", Controls.UsPocketTechStack )
	TechTrade.ThemPocketTechIM = StackInstanceManager( "PocketTech", "Button", Controls.ThemPocketTechStack )
	TechTrade.UsTableTechIM  = StackInstanceManager( "TableTech", "Container", Controls.UsTableTechStack )
	TechTrade.ThemTableTechIM = StackInstanceManager( "TableTech", "Container", Controls.ThemTableTechStack )
	TechTrade.isTechIM = TechTrade.UsPocketTechIM ~= nil and TechTrade.ThemPocketTechIM ~= nil and TechTrade.UsTableTechIM ~= nil and TechTrade.ThemTableTechIM ~= nil
end

-- ==========================================
-- 2. UI 刷新与点击事件
-- ==========================================
-- true 可以交易 false 不可以交易。
function TechTrade:SetControl(id, is)
	local button = Controls[id]
	local stack = self.Controls[ id ]
	stack:CalculateSize()
	stack:SetHide(stack:GetSizeY() == 0 or not is or stack:IsHidden())
	button:SetHide(stack:GetSizeY() == 0)
	button:SetDisabled(not is)
	button:SetText( (stack:IsHidden() and "[ICON_PLUS]" or "[ICON_MINUS]") .. self.Labels[id])
	button:GetTextControl():SetColorByName(is and "Beige_Black" or "Gray_Black")
	button:SetToolTipString( is and self.TipsEnable[id] or self.TipsDisable[id] )
	button:ClearCallback(Mouse.eLClick)
	button:RegisterCallback( Mouse.eLClick, function ()
		stack:CalculateSize()
		stack:SetHide(not stack:IsHidden())
		self:SetControl(id, is)
	end )
end

-- 添加科技按钮
function TechTrade:Instance(tech, instanceManager, pendingTechs, callback)
	local instance = instanceManager:GetInstance()
	-- 待扩展图标
	instance.Button:SetText( "[COLOR_YIELD_GOLD]".. L( tech.Description ).. "[ENDCOLOR]")
	instance.Button:SetVoid1( tech.ID )
	instance.Button:SetToolTipCallback( function () return LuaEvents.TechTooltip.Call(tech.ID) end )
	instance.Button:SetToolTipType( "EUI_ItemTooltip" )
	instance.Button:RegisterCallback( Mouse.eLClick, function()
		local playerID = self:GetPlayerID(pendingTechs)
		local realGold = self.RealGold[playerID] or 0
		local virtualGold = self:GetVirtual(playerID)
		local isClearTable = callback(playerID, realGold, virtualGold)
		self:RefreshTechDisplay()
		self.DoUIDealChangedByHuman( isClearTable )
	end )
	return instance
end

-- 绑定添加科技
function TechTrade:AddTech(tech, instanceManager, pendingTechs)
	return self:Instance(tech, instanceManager, pendingTechs, function(playerID, gold, virtualGold)
		pendingTechs[ tech.ID ] = true
		virtualGold[ tech.ID ] = TechTrade:CalculateTechValue( tech.ID, playerID )
		-- 添加科技时临时增加金币，用于映射科技价值
		Players[playerID]:ChangeGold(virtualGold[ tech.ID ])
		if not self.isAddGold[playerID] then
			self.isAddGold[playerID] = true
			self.deal:AddGoldTrade(playerID, virtualGold[ tech.ID ] + gold)
		else
			self.deal:ChangeGoldTrade(playerID, self:GetVirtualGold(playerID) + gold)
		end
	end)
end

-- 绑定移除科技
function TechTrade:RemoveTech(tech, instanceManager, pendingTechs)
	return self:Instance(tech, instanceManager, pendingTechs, function(playerID, gold, virtualGold) 
		-- 移除科技时移除临时增加的金币
		Players[playerID]:ChangeGold(- virtualGold[ tech.ID ])
		pendingTechs[ tech.ID ] = nil
		virtualGold[ tech.ID ] = nil
		self:RemoveByType(playerID, function()
			self.deal:ChangeGoldTrade(playerID, self:GetVirtualGold(playerID) + gold)
		end)
		return true
	end)
end

-- 刷新技术显示（已选交易）
function TechTrade:RefreshTechDisplay()
	local usTechCount = 0
	local themTechCount = 0
	self.UsTableTechIM:ResetInstances()
	self.ThemTableTechIM:ResetInstances()

	self:Each(true, function(techID, value)
		usTechCount = usTechCount + 1
		self:RemoveTech(GameInfo.Technologies[ techID ], self.UsTableTechIM, self.UsPendingTechs)
	end) 

	self:Each(false, function(techID, value)
		themTechCount = themTechCount + 1
		self:RemoveTech(GameInfo.Technologies[ techID ], self.ThemTableTechIM, self.ThemPendingTechs)
	end)

	Controls.UsTableTechStack:SetHide( usTechCount <= 0 )
	Controls.ThemTableTechStack:SetHide( themTechCount <= 0 )
end

function TechTrade:SetPocketTechs( instanceManager, fromPlayerID, toPlayerID, pendingTable )
	instanceManager:ResetInstances()

	local toTechs = Teams[ Players[toPlayerID]:GetTeam() ]:GetTeamTechs()
	local fromTechs = Teams[ Players[fromPlayerID]:GetTeam() ]:GetTeamTechs()

	for tech in GameInfo.Technologies() do
		if fromTechs:HasTech( tech.ID ) and not toTechs:HasTech( tech.ID ) and not pendingTable[ tech.ID ]	then
			self:AddTech(tech, instanceManager, pendingTable)
		end
	end
end

-- ==========================================
-- 3. 外部调用钩子 (Hooks)
-- ==========================================

function TechTrade:OnTechResetDisplay( ourPlayerID, theirPlayerID, isPVP )
	if not self.isTechIM then return end
	-- 修改科技框时进行撬锁
	self.isLock = false
    self.UsPlayerID = ourPlayerID
    self.ThemPlayerID = theirPlayerID
	self.UsPocketTechIM:ResetInstances()
	self.ThemPocketTechIM:ResetInstances()
	-- 清空重置
	if not isPVP then
		-- 正常模式：填充科技，显示按钮

		local is = {
			UsPocketTech = self:IsPossibleToTradeItem(ourPlayerID, theirPlayerID),
			ThemPocketTech = self:IsPossibleToTradeItem(theirPlayerID, ourPlayerID),
		}

		self:SetPocketTechs( self.UsPocketTechIM, ourPlayerID, theirPlayerID, self.UsPendingTechs )
		self:SetPocketTechs( self.ThemPocketTechIM, theirPlayerID, ourPlayerID, self.ThemPendingTechs )
		self:RefreshTechDisplay()
		
		for k, v in pairs( TechTrade.Controls ) do self:SetControl(k, is[k]) end
	else
		-- PVP 模式：只隐藏，不填充
		self:SetControl("UsPocketTech", isPVP)
		self:SetControl("ThemPocketTech", isPVP)
	end
end

-- 清理数据(每一次清理的时候都需要根据is来决定扣款，true 已经扣款。)
function TechTrade:clear(is)
	if self.isLock then return end
	if not is then
		-- 撤销双方临时增加的金币
		self:Each(true, function(techID, value) Players[self.UsPlayerID]:ChangeGold(-self.UsVirtualGold[techID]) end)
		self:Each(false, function(techID, value) Players[self.ThemPlayerID]:ChangeGold(-self.ThemVirtualGold[techID]) end)
	end
	self.RealGold = {}
	self.isAddGold = {}
	self.UsPendingTechs = {}
	self.ThemPendingTechs = {}
	self.UsVirtualGold = {}
	self.ThemVirtualGold = {}
	self:RemoveByType(self.UsPlayerID);
	self:RemoveByType(self.ThemPlayerID);
	self:RefreshTechDisplay()
	self.DoUIDealChangedByHuman()
end

-- 外部接口：是否上锁
function TechTrade:LockDeal() self.isLock = self:HasTechDeal() end

-- ------------------------------------------
-- 以下是原生金币接管
-- ------------------------------------------

function TechTrade:OnGoldResetDisplay( ourPlayerID, theirPlayerID, IsCiv5BNW )
	self:GoldToolTip(Controls.UsPocketGold, ourPlayerID, theirPlayerID, IsCiv5BNW)
	self:GoldToolTip(Controls.ThemPocketGold, theirPlayerID, ourPlayerID, IsCiv5BNW)
end
-- 金币控件现示
function TechTrade:OnGoldAmount( fromPlayerID, isFromUs, data1 )
	local total = self.deal:GetGoldAvailable(fromPlayerID, -1) - self:GetVirtualGold(fromPlayerID)
	local usHasRealGold = self.RealGold[self.UsPlayerID] ~= nil
	local themHasRealGold = self.RealGold[self.ThemPlayerID] ~= nil

	Controls.UsPocketGold:SetHide( usHasRealGold )
	Controls.ThemPocketGold:SetHide( themHasRealGold )
	Controls.UsTableGold:SetHide( not usHasRealGold )
	Controls.ThemTableGold:SetHide( not themHasRealGold )

	-- update quantity
	;(isFromUs and Controls.UsGoldAmount or Controls.ThemGoldAmount):SetText( self.RealGold[fromPlayerID] or 0 )
	;(isFromUs and Controls.UsTableGold or Controls.ThemTableGold):LocalizeAndSetToolTip( "TXT_KEY_DIPLO_CURRENT_GOLD",  total) -- This is -1 because we're not changing anything right now
end

-- 添加金币
function TechTrade:AddGoldTrade( control, playerID, gold )
	local virtualGold = self:GetVirtualGold(playerID)
	local total = self.deal:GetGoldAvailable( playerID, -1 ) - virtualGold
	local realGold = math.min( UI.ShiftKeyDown() and math.huge or gold,  total)
	self.RealGold[playerID] = realGold
	if not self.isAddGold[playerID] then
		self.isAddGold[playerID] = true
		self.deal:AddGoldTrade( playerID, realGold )
	else
		self.deal:ChangeGoldTrade( playerID, realGold + virtualGold)
	end
	control:TakeFocus()
	return self.DoUIDealChangedByHuman()
end

-- 移除金币
function TechTrade:RemoveGoldTrade(playerID)
	self.RealGold[playerID] = nil
	self:RemoveByType(playerID, function(virtualGold) self.deal:ChangeGoldTrade(playerID, virtualGold) end)
    return self.DoUIDealChangedByHuman(true)
end

-- 修改金币
function TechTrade:ChangeGoldTrade( string, control, playerID, parentControl )
	local gold = tonumber( string ) or 0
	local virtualGold = self:GetVirtualGold(playerID)
	local total = self.deal:GetGoldAvailable( playerID, TradeableItems.TRADE_ITEM_GOLD ) - virtualGold
	local realGold = math.min( gold, total )
	self.RealGold[playerID] = realGold
	self.deal:ChangeGoldTrade( playerID, realGold + virtualGold)
	control:SetText( realGold )
	parentControl:LocalizeAndSetToolTip( "TXT_KEY_DIPLO_CURRENT_GOLD", self.deal:GetGoldAvailable( playerID, -1) - virtualGold )
end

-- ------------------------------------------
-- 以下是交易栏金币被AI修改
-- ------------------------------------------

function TechTrade:OnEqualizeDeal()
	-- 当前调整之后的总金额
	local usGold = self.deal:GetGoldTrade(self.UsPlayerID)
	local themGold = self.deal:GetGoldTrade(self.ThemPlayerID)
	self:CheckGold(TechTrade.UsPlayerID, usGold)
	self:CheckGold(TechTrade.ThemPlayerID, themGold)
	self.DoUIDealChangedByHuman()
end

-- ==========================================
-- 4. 执行逻辑
-- ==========================================

-- 返回原生判断
function TechTrade:IsPossibleToTradeItem(playerID, toPlayerID, isGold)
	return self.deal:IsPossibleToTradeItem( playerID, toPlayerID, TradeableItems.TRADE_ITEM_GOLD, isGold and 1 or 0 )		-- 1 here is 1 Gold, which is the minimum possible
end

-- 设置金币提示
function TechTrade:GoldToolTip(control, playerID, toPlayerID, IsCiv5BNW)
	local is = self:IsPossibleToTradeItem(playerID, toPlayerID, true)
	local gold = self.deal:GetGoldAvailable(playerID, -1)									-- This is -1 because we're not changing anything right now
	local text = gold  .. " " .. L"TXT_KEY_DIPLO_GOLD"
	local notText = "[COLOR_WARNING_TEXT]"..L"TXT_KEY_DIPLO_NEED_DOF_TT_ONE_LINE".."[ENDCOLOR]"
	self.SetEnabledAndTextAndToolTip(control, is and gold > 0, text, IsCiv5BNW and not is and notText)
end

-- 移除金币项
function TechTrade:RemoveByType(playerID, callback)
	if playerID == nil then return end
	local isGold = self.RealGold[playerID] ~= nil
	local virtualGold = self:GetVirtualGold(playerID)
	local is = virtualGold > 0 or isGold
	self.isAddGold[playerID] = is
	if is then 
		if callback then callback(virtualGold) end
	else
		self.deal:RemoveByType(TradeableItems.TRADE_ITEM_GOLD, playerID)
	end
	return is
end

-- 获取科技，并撤销虚拟金币。
function TechTrade:GrantTech( techID, toPlayerID, virtualGold )
	local player = Players[ toPlayerID ]
	local teamTechs = Teams[ player:GetTeam() ]:GetTeamTechs()
	if not teamTechs:HasTech( techID ) then
		local gold = Players[toPlayerID]:GetGold()
		teamTechs:SetHasTech( techID, true )
		Players[toPlayerID]:SetGold(gold - (virtualGold[techID] or 0))
	end
end

-- 设置交易桌上所有科技，并且执行清理
-- 交易成功 将科技获得方所得金币扣除，（交易成功代表临时金币已被交易入对方账户。）
function TechTrade:ExecutePendingTechDeal(usPlayerID, ThemPlayerID)
	self:Each(true, function(techID, value) self:GrantTech( techID, ThemPlayerID , self.UsVirtualGold) end)
	self:Each(false, function(techID, value) self:GrantTech( techID, usPlayerID, self.ThemVirtualGold) end)
	self:clear(true)
end

-- 遍历 (true 我方 false 对方 nil 所有)
function TechTrade:Each(is, callback)
	if is == nil then self:Each(true, callback) end
	for id, value in pairs(is and self.UsPendingTechs or self.ThemPendingTechs ) do
		if value then callback(id, value) end
	end
end

-- 计算交易桌上的科技 (true 我方 false 对方 nil 所有)
function TechTrade:Count( is )
	local count = 0
	self:Each(is, function() count = count + 1 end)
	return count
end

-- 判断科技是否在交易桌上
function TechTrade:HasTechs( pendingTable ) return self:Count(pendingTable == self.UsPendingTechs) > 0 end

-- 判断交易桌上是否有科技
function TechTrade:HasTechDeal() return self:Count() > 0 end

-- 计算科技虚拟金币价值
function TechTrade:CalculateTechValue( techID, playerID )
	local tech = GameInfo.Technologies[ techID ]
	if not tech then return 0 end

	local player = Players[ playerID ]
	if not player then return 0 end

	local teamTechs = Teams[ player:GetTeam() ]:GetTeamTechs()

	-- 科技基础科研成本
	local totalCost = tech.Cost or 0

	-- 已投入的科研点数
	local progress = teamTechs:GetResearchProgress( techID ) or 0

	-- 剩余科研成本
	local value = totalCost - progress

	-- 返回非负整数
	return math.max( 0, math.floor( value ) )
end

-- 获取当前player的虚拟金币表的总值
function TechTrade:GetVirtualGold(playerID) return self:CalcVirtualGold(self:GetVirtual(playerID)) end

-- 计算当前虚拟金币表的总值
function TechTrade:CalcVirtualGold(Virtual)
	local virtualGold = 0
	for _, gold in pairs(Virtual) do virtualGold = virtualGold + gold end
	return virtualGold
end

-- 获取虚拟金币表嗯
function TechTrade:GetVirtual(playerID) return playerID == self.UsPlayerID and self.UsVirtualGold or self.ThemVirtualGold end

-- 获取交易对象ID
function TechTrade:GetPlayerID(pendingTechs) return pendingTechs == self.UsPendingTechs and self.UsPlayerID or self.ThemPlayerID end

-- 获取科技列表
function TechTrade:GetPendingTechs(playerID) return playerID == self.UsPlayerID and self.UsPendingTechs or self.ThemPendingTechs end

-- 校验变化的交易栏
function TechTrade:CheckGold(playerID, gold)
	local virtual = self:GetVirtualGold(playerID)
	local total = virtual + (self.RealGold[playerID] or 0)
	if gold == total then return end							-- 等于总值，什么都不用做
	if gold > total then										-- 大于总值，直接增加真实金币
		self.RealGold[playerID] = gold - virtual
	else														-- 小于总值，需要清理科技
		self:ClearPlayerTechs(playerID)							-- 清理科技相关的一切，包括虚拟金币、账本等
		if gold > 0 then										-- 调整后的真实金币仍然存在
			self.RealGold[playerID] = gold
			self.isAddGold[playerID] = true
			self.deal:ChangeGoldTrade(playerID, gold)
		else													-- 调整后的金币为0，进行收尾。
			self.RealGold[playerID] = nil
			self:RemoveByType(playerID)
		end
	end
end 

-- 清理交易栏科技
function TechTrade:ClearPlayerTechs(playerID)
	local is = playerID == self.UsPlayerID
	local virtualGold = self:GetVirtual(playerID)
	local pendingTechs = self:GetPendingTechs(playerID)
	self:Each(is, function(techID, value) 
		Players[playerID]:ChangeGold( -virtualGold[techID] )
		pendingTechs[techID] = nil
		virtualGold[techID] = nil
	end)
end

-- ==========================================
-- 5. 回传消息监听
-- ==========================================
Events.AILeaderMessage.Add(function (playerID, diploUIStateID, leaderMessage, animationAction, data1)
	local is = diploUIStateID == DiploUIStateTypes.DIPLO_UI_STATE_BLANK_DISCUSSION or diploUIStateID == DiploUIStateTypes.DIPLO_UI_STATE_BLANK_DISCUSSION_MEAN_AI
	if TechTrade.isLock and is then
		TechTrade.isLock = false
		TechTrade:ExecutePendingTechDeal(Game.GetActivePlayer(), playerID)
	elseif diploUIStateID ~= DiploUIStateTypes.DIPLO_UI_STATE_TRADE_AI_REJECTS_OFFER then
		TechTrade:clear()
	end
end)